import Foundation

/// Favoris de la barre latérale d'Apple Mail (`Favorites` dans `com.apple.mail.plist`) : seuls les dossiers des comptes
/// IMAP comptent ; Réception, VIP, Marqués, Brouillons, Envoyés sont déjà dans la barre de MAiLS.
public enum AppleMailFavorites {
    public enum Failure: Error { case unknownFormat }

    /// Chemins des dossiers favoris, séparés par `/` et décodés (`EMPLOI/CAP EMPLOI`).
    public static func paths(_ data: Data) throws -> [String] {
        guard let root = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let favorites = root["Favorites"] as? [[String: Any]] else { throw Failure.unknownFormat }
        return favorites.compactMap { item in
            guard (item["MailboxUidType"] as? Int ?? 0) == 0,
                  let identifier = item["MailboxUidPersistentIdentifier"] as? String,
                  let url = URL(string: identifier), url.scheme == "imap" || url.scheme == "imaps" else { return nil }
            let path = String(url.path(percentEncoded: true).drop { $0 == "/" })
            return path.removingPercentEncoding.flatMap { $0.isEmpty ? nil : $0 }
        }
    }

    /// Identifiants des dossiers de MAiLS qui correspondent, quel que soit le séparateur du serveur ; sans casse.
    public static func matches(_ paths: [String], in folders: [FolderSummary]) -> [Int64] {
        let wanted = Set(paths.map { $0.lowercased() })
        return folders.filter { folder in
            let normalized = folder.delimiter == "/" ? folder.path : folder.path.replacingOccurrences(of: folder.delimiter, with: "/")
            return wanted.contains(normalized.lowercased()) || wanted.contains(MailboxText.decode(normalized).lowercased())
        }.map(\.id)
    }
}
