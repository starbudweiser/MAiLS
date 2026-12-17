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
}

extension AppModel {
    /// Compte dont la barre montre l'arbre des dossiers.
    private var treeAccountID: Int64? {
        folders.first.flatMap { accountID(ofFolder: $0.id) } ?? accounts.first?.id ?? nil
    }

    /// « Nouveau dossier… » à la racine du compte affiché.
    func askNewFolder() {
        guard let account = treeAccountID else { return }
        let delimiter = folders.compactMap { $0.role == nil ? $0.delimiter : nil }.first ?? folders.first?.delimiter ?? "/"
        folderCreation = FolderCreation(accountID: account, parentPath: nil, parentName: nil, delimiter: delimiter)
    }

    /// « Nouveau sous-dossier… » : `path` est le nom brut du parent (dossier réel ou simple niveau de l'arbre).
    func askNewFolder(inside path: String, delimiter: String?) {
        guard let account = treeAccountID else { return }
        folderCreation = FolderCreation(
            accountID: account, parentPath: path, parentName: MailboxText.decode(path), delimiter: delimiter ?? folders.first?.delimiter ?? "/")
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
        let raw = (request.parentPath.map { $0 + request.delimiter } ?? "") + MailboxText.encode(trimmed)
        Task {
            do {
                try await session.createFolder(path: raw)
                await refreshAllFolders()
                if let parent = request.parentPath { expand(parent) }
                if let created = foldersByAccount[request.accountID]?.first(where: { $0.path == raw }) { selectFolder(created.id) }
            } catch {
                actionFailure = L("folder.new.failed", String(describing: error))
            }
        }
    }
}
