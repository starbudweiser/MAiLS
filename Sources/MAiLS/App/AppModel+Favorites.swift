import AppKit
import MAiLSCore

/// Favoris d'Apple Mail repris comme dossiers épinglés (menu Compte). macOS protège le conteneur de Mail : le fichier
/// se désigne dans la fenêtre d'ouverture, déjà placée dessus.
extension AppModel {
    /// Le vrai dossier personnel (dans le bac à sable, `NSHomeDirectory` désigne le conteneur de l'appli).
    private var realHome: URL? {
        getpwuid(getuid())?.pointee.pw_dir.map { URL(fileURLWithPath: String(cString: $0)) }
    }

    private var mailPreferences: URL? {
        realHome?.appendingPathComponent("Library/Containers/com.apple.mail/Data/Library/Preferences/com.apple.mail.plist")
    }

    /// Menu « Importer les favoris d'Apple Mail… ».
    func importAppleFavorites() {
        let panel = NSOpenPanel()
        panel.message = L("favorites.panel")
        panel.prompt = L("filter.import.choose")
        panel.showsHiddenFiles = true
        panel.allowedContentTypes = [.propertyList]
        panel.directoryURL = mailPreferences?.deletingLastPathComponent()
        panel.nameFieldStringValue = "com.apple.mail.plist"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url), let paths = try? AppleMailFavorites.paths(data) else {
            actionFailure = L("favorites.unreadable")
            return
        }
        Task {
            let added = await pin(paths)
            showSendToast(paths.isEmpty ? L("favorites.none")
                          : added == 0 ? L("favorites.already") : L(added == 1 ? "favorites.added.one" : "favorites.added", added))
        }
    }

    /// Épingle les dossiers trouvés dans tous les comptes ; rend le nombre de nouveaux épinglés.
    private func pin(_ paths: [String]) async -> Int {
        let folders = allFolders
        let ids = Set(AppleMailFavorites.matches(paths, in: folders))
        var added = 0
        for folder in folders where ids.contains(folder.id) && !folder.pinned {
            if (try? await store.setPinned(folderID: folder.id, pinned: true)) != nil { added += 1 }
        }
        return added
    }

    private var allFolders: [FolderSummary] { foldersByAccount.values.flatMap { $0 } }
}
