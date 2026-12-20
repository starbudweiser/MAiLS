import AppKit
import MAiLSCore

/// Plusieurs messages choisis (⇧-clic, ⌘-clic, ⌘A), comme dans Mail.
extension AppModel {
    /// La liste a une sélection multiple : on retient les messages eux-mêmes, pas leurs rangs, qui bougent.
    func selectMany(_ rows: [MessageSummary]) {
        clearSelection()
        bulk = rows
    }

    var hasBulk: Bool { bulk.count > 1 }
    var bulkIsRead: Bool { bulk.allSatisfy { $0.flags.contains(.seen) } }

    /// Dossier d'arrivée de ce rôle pour le compte d'un message, s'il n'y est pas déjà.
    func target(_ role: String, from folderID: Int64) -> (account: Int64, path: String)? {
        guard let account = accountID(ofFolder: folderID), let all = foldersByAccount[account],
              let current = all.first(where: { $0.id == folderID }), let goal = all.first(where: { $0.role == role }),
              goal.id != current.id
        else { return nil }
        if role == "inbox", !["archive", "trash", "junk"].contains(current.role) { return nil }
        return (account, goal.path)
    }

    private func folderID(of row: MessageSummary) -> Int64? { row.folderID ?? selectedFolderID }

    func canMoveBulk(toRole role: String) -> Bool {
        !showSignatures && hasBulk && bulk.contains { row in folderID(of: row).map { target(role, from: $0) != nil } ?? false }
    }

    /// Les UID de chaque dossier ; une ligne regroupée vaut pour toute sa conversation.
    func bulkUIDs(_ rows: [MessageSummary]) async -> [Int64: [UInt32]] {
        var found: [Int64: [UInt32]] = [:]
        var threads: [Int64: [String]] = [:]
        let grouped = query?.grouped == true && query?.filter == nil && query?.search == nil
        for row in rows {
            guard let folder = folderID(of: row) else { continue }
            if grouped, row.threadCount > 1, let thread = row.threadID { threads[folder, default: []].append(thread) }
            found[folder, default: []].append(row.uid)
        }
        for (folder, ids) in threads {
            let uids = (try? await store.threadUIDs(ids, folderID: folder)) ?? []
            found[folder] = Array(Set(found[folder, default: []] + uids))
        }
        return found
    }

    /// Au-delà de cinquante messages, une confirmation : l'annulation ne dure que huit secondes.
    func moveBulk(toRole role: String, confirmed: Bool = false) {
        guard canMoveBulk(toRole: role) else { return }
        if !confirmed, bulk.count > 50 {
            pendingBulkRole = role
            return
        }
        pendingBulkRole = nil
        moveRows(bulk, toRole: role)
    }

    /// Déplace ces messages, chacun avec la session et les dossiers de son propre compte (une boîte « À traiter » mêle les comptes).
    func moveRows(_ rows: [MessageSummary], toRole role: String) {
        if role == "inbox" { trustRestored(rows, from: messageFolderID) }
        Sounds.play(role == "trash" || role == "junk" ? .trash : role == "archive" ? .archive : .move)
        Task {
            let found = await bulkUIDs(rows)
            clearSelection()
            var ids: [Int64] = []
            for (folder, uids) in found {
                guard let goal = target(role, from: folder), let session = sessions[goal.account] else { continue }
                ids += (try? await session.perform(.move(to: goal.path), folderID: folder, uids: uids, delay: Self.undoDelay)) ?? []
            }
            await keepUndoable(ids)
        }
    }

    /// Messages glissés qui peuvent aller dans ce dossier : même compte, autre dossier.
    private func droppable(on folder: FolderSummary) -> [MessageSummary] {
        guard !showSignatures, let account = accountID(ofFolder: folder.id) else { return [] }
        return draggedMessages.filter { row in
            folderID(of: row).map { $0 != folder.id && accountID(ofFolder: $0) == account } ?? false
        }
    }

    func canDrop(on folder: FolderSummary) -> Bool { !droppable(on: folder).isEmpty }

    /// Dépose les messages glissés dans un dossier ; annulable avec Z comme les autres déplacements.
    @discardableResult
    func dropDragged(on folder: FolderSummary) -> Bool {
        let rows = droppable(on: folder)
        guard !rows.isEmpty, let account = accountID(ofFolder: folder.id), let session = sessions[account] else { return false }
        draggedMessages = []
        if folder.role == "inbox" { trustRestored(rows, from: messageFolderID) }
        Sounds.play(.move)
        // Le message ouvert part avec les autres : la liste passe au suivant, comme après un archivage.
        if hasBulk || rows.contains(where: { $0.uid == selectedMessage?.uid && folderID(of: $0) == messageFolderID }) {
            advanceSelection = true
            clearSelection()
        }
        Task {
            var ids: [Int64] = []
            for (source, uids) in await bulkUIDs(rows) {
                ids += (try? await session.perform(.move(to: folder.path), folderID: source, uids: uids, delay: Self.undoDelay)) ?? []
            }
            await keepUndoable(ids)
        }
        return true
    }

    /// Boîtes communes (« Réception », « Envoyés » de tous les comptes) : chaque message va dans le dossier de ce rôle de son compte.
    private func droppable(onRole role: String) -> [(row: MessageSummary, folder: Int64)] {
        guard !showSignatures else { return [] }
        return draggedMessages.compactMap { row in
            guard let folder = folderID(of: row), let account = accountID(ofFolder: folder),
                  let goal = foldersByAccount[account]?.first(where: { $0.role == role }), goal.id != folder
            else { return nil }
            return (row, folder)
        }
    }

    func canDrop(onRole role: String) -> Bool { !droppable(onRole: role).isEmpty }

    @discardableResult
    func dropDragged(onRole role: String) -> Bool {
        let rows = droppable(onRole: role).map(\.row)
        guard !rows.isEmpty else { return false }
        draggedMessages = []
        if role == "inbox" { trustRestored(rows, from: messageFolderID) }
        if hasBulk || rows.contains(where: { $0.uid == selectedMessage?.uid && folderID(of: $0) == messageFolderID }) {
            advanceSelection = true
            clearSelection()
        }
        Task {
            var ids: [Int64] = []
            for (source, uids) in await bulkUIDs(rows) {
                guard let account = accountID(ofFolder: source), let session = sessions[account],
                      let goal = foldersByAccount[account]?.first(where: { $0.role == role })
                else { continue }
                ids += (try? await session.perform(.move(to: goal.path), folderID: source, uids: uids, delay: Self.undoDelay)) ?? []
            }
            await keepUndoable(ids)
        }
        return true
    }

    func toggleReadBulk() {
        let read = !bulkIsRead
        let rows = bulk
        bulk = rows.map { row in
            var row = row
            if read { row.flags.insert(.seen) } else { row.flags.remove(.seen) }
            return row
        }
        Task {
            for (folder, uids) in await bulkUIDs(rows) {
                guard let account = accountID(ofFolder: folder), let session = sessions[account] else { continue }
                _ = try? await session.perform(.seen(read), folderID: folder, uids: uids)
            }
        }
    }
}
