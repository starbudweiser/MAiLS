import Foundation
import MAiLSCore

/// Où créer un dossier : à la racine du compte, ou dans un dossier existant.
struct FolderCreation: Identifiable {
    let id = UUID()
    var accountID: Int64
    /// Nom brut (UTF-7 modifié) du dossier parent ; nil : à la racine.
    var parentPath: String?
    var parentName: String?
    var delimiter: String
    /// Renommer ce dossier existant plutôt qu'en créer un.
    var renaming: FolderSummary?
    var initialName: String { renaming.map { Self.lastComponent($0) } ?? "" }

    static func lastComponent(_ folder: FolderSummary) -> String {
        MailboxText.decode(folder.path.components(separatedBy: folder.delimiter).last ?? folder.path)
    }
}

extension AppModel {
    /// Compte dont la barre montre l'arbre des dossiers.
    private var treeAccountID: Int64? {
        folders.first.flatMap { accountID(ofFolder: $0.id) } ?? accounts.first?.id ?? nil
    }

    /// « Nouveau dossier… » : dans le dossier choisi s'il y en a un (un dossier perso), sinon à la racine du compte affiché.
    func askNewFolder() {
        if let selected = selectedFolder, selected.role == nil { return askNewFolder(inside: selected.path, delimiter: selected.delimiter) }
        guard let account = treeAccountID else { return }
        let delimiter = folders.compactMap { $0.role == nil ? $0.delimiter : nil }.first ?? folders.first?.delimiter ?? "/"
        folderCreation = FolderCreation(accountID: account, parentPath: nil, parentName: nil, delimiter: delimiter)
    }

    /// Dans le dossier `path` (nom brut ; un dossier réel ou un simple niveau de l'arbre).
    func askNewFolder(inside path: String, delimiter: String?) {
        guard let account = treeAccountID else { return }
        folderCreation = FolderCreation(
            accountID: account, parentPath: path, parentName: MailboxText.decode(path), delimiter: delimiter ?? folders.first?.delimiter ?? "/")
    }

    /// « Renommer… » un dossier perso (jamais les cinq principaux ni les Indésirables).
    func canRenameFolder(_ folder: FolderSummary) -> Bool { !Self.isMainFolder(folder) && folder.role != "junk" }

    func askRename(_ folder: FolderSummary) {
        guard canRenameFolder(folder), let account = accountID(ofFolder: folder.id) else { return }
        folderCreation = FolderCreation(accountID: account, parentPath: nil, parentName: nil, delimiter: folder.delimiter, renaming: folder)
    }

    /// Le nom saisi est-il utilisable ? (non vide, sans le séparateur de hiérarchie, sans caractère de contrôle)
    static func folderNameIssue(_ name: String, delimiter: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return nil }
        let banned = delimiter == "/" ? ["/", "\\"] : [delimiter, "/", "\\"]
        let listed = banned.map { "« \($0) »" }.joined(separator: " ")
        if banned.contains(where: { trimmed.contains($0) }) || trimmed.unicodeScalars.contains(where: { $0.value < 0x20 }) {
            return L("folder.new.badChar", listed)
        }
        return nil
    }

    /// Crée le dossier sur le serveur puis relit la barre, et s'y place.
    func createFolder(named name: String) {
        guard let request = folderCreation else { return }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, Self.folderNameIssue(trimmed, delimiter: request.delimiter) == nil,
              let session = sessions[request.accountID] else { return }
        folderCreation = nil
        if let folder = request.renaming { return renameFolder(folder, to: trimmed, request: request, session: session) }
        let raw = (request.parentPath.map { $0 + request.delimiter } ?? "") + MailboxText.encode(trimmed)
        Task {
            @MainActor func reveal() -> Bool {
                keepVisible(raw)
                if let parent = request.parentPath { expand(parent) }
                guard let folder = foldersByAccount[request.accountID]?.first(where: { $0.path == raw }) else { return false }
                selectFolder(folder.id)
                return true
            }
            do {
                try await session.createFolder(path: raw)
                await refreshAllFolders()
                _ = reveal()
            } catch {
                // Le dossier existe déjà (souvent masqué parce que vide) : on le montre au lieu d'afficher un refus.
                if String(describing: error).contains("ALREADYEXISTS") {
                    await refreshAllFolders()
                    if reveal() { return showSendToast(L("folder.new.exists", trimmed)) }
                    return actionFailure = L("folder.new.existsHidden", trimmed)
                }
                actionFailure = L("folder.new.failed", String(describing: error))
            }
        }
    }

    private func renameFolder(_ folder: FolderSummary, to name: String, request: FolderCreation, session: AccountSession) {
        guard name != FolderCreation.lastComponent(folder) else { return }
        let prefix = folder.path.range(of: request.delimiter, options: .backwards).map { String(folder.path[..<$0.upperBound]) } ?? ""
        let new = prefix + MailboxText.encode(name)
        Task {
            do {
                try await session.renameFolder(from: folder.path, to: new, delimiter: request.delimiter)
                movePaths(from: folder.path, to: new, delimiter: request.delimiter)
                await refreshAllFolders()
            } catch {
                actionFailure = L("folder.rename.failed", String(describing: error))
            }
        }
    }
}
