import Foundation
import MAiLSCore

/// Ce qui attend la confirmation avant d'être effacé pour de bon : des UID par dossier.
struct DeleteRequest {
    var uids: [Int64: [UInt32]]
    /// Vider un dossier entier (`trash` ou `junk`) plutôt que supprimer la sélection.
    var emptying: String?
    var count: Int { uids.values.reduce(0) { $0 + $1.count } }
}

/// Suppression définitive, comme dans Mail : dans la Corbeille et les Indésirables seulement, et toujours confirmée.
extension AppModel {
    private func isDisposable(_ folderID: Int64?) -> Bool {
        guard let folderID, let role = folderAnywhere(folderID)?.role else { return false }
        return role == "trash" || role == "junk"
    }

    /// Les messages choisis sont tous dans la Corbeille ou les Indésirables.
    var canDeleteForever: Bool {
        guard !showSignatures, !inMode else { return false }
        if hasBulk { return bulk.allSatisfy { isDisposable($0.folderID ?? selectedFolderID) } }
        return selectedMessage != nil && isDisposable(messageFolderID)
    }

    func askDeleteForever() {
        guard canDeleteForever else { return }
        let rows = hasBulk ? bulk : selectedMessage.map { [$0] } ?? []
        let fallback = messageFolderID
        Task {
            var uids: [Int64: [UInt32]] = [:]
            for row in rows {
                guard let folderID = row.folderID ?? fallback else { continue }
                uids[folderID, default: []] += await rowUIDs(row, folderID: folderID, uid: row.uid)
            }
            guard !uids.isEmpty else { return }
            pendingDelete = DeleteRequest(uids: uids)
        }
    }

    /// « Vider la corbeille » : tous les messages que MAiLS connaît dans ce dossier.
    func askEmpty(_ folder: FolderSummary) {
        guard let role = folder.role, role == "trash" || role == "junk" else { return }
        Task {
            guard let uids = try? await store.localUIDs(folderID: folder.id), !uids.isEmpty else { return showSendToast(L("delete.nothing")) }
            pendingDelete = DeleteRequest(uids: [folder.id: Array(uids)], emptying: role)
        }
    }

    var currentTrash: FolderSummary? { folders.first { $0.role == "trash" } }

    /// Après confirmation. Rien ne s'annule : l'ordre part tout de suite au serveur.
    func deleteForever() {
        guard let request = pendingDelete else { return }
        pendingDelete = nil
        advanceAndReload()
        Task {
            for (folderID, uids) in request.uids {
                guard let session = accountID(ofFolder: folderID).flatMap({ sessions[$0] }) else { continue }
                _ = try? await session.perform(.delete, folderID: folderID, uids: uids)
            }
        }
    }

    // MARK: Supprimer un dossier

    /// Un dossier perso, sans sous-dossier : ni les cinq principaux ni les Indésirables, que le serveur gère.
    func canDeleteFolder(_ folder: FolderSummary, hasChildren: Bool) -> Bool {
        !hasChildren && !Self.isMainFolder(folder) && folder.role != "junk"
    }

    /// Après confirmation : le serveur supprime le dossier et ses messages, puis la barre est relue.
    func deleteFolder() {
        guard let folder = pendingFolderDelete else { return }
        pendingFolderDelete = nil
        guard let session = accountID(ofFolder: folder.id).flatMap({ sessions[$0] }) else { return }
        Task {
            do {
                try await session.deleteFolder(path: folder.path)
                await refreshAllFolders()
            } catch {
                actionFailure = L("folder.delete.failed", String(describing: error))
            }
        }
    }
}
