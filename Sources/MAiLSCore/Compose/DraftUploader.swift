import Foundation

/// Brouillons rangés sur le serveur, dans le dossier « Brouillons » du compte : ils se retrouvent sur les autres appareils.
public enum DraftUploader {
    /// Dépose la nouvelle version puis efface l'ancienne : en cas de coupure, on garde au pire deux versions, jamais aucune.
    public static func save(_ message: OutgoingMessage, account: AccountConfig, password: String, path: String,
                            replacing oldID: String?) async throws {
        try await IMAPSession.withSession(endpoint: account.endpoint) { session in
            try await session.login(username: account.username, password: password)
            try await session.append(message.data(), to: path, draft: true)
            if let oldID, oldID != message.messageID { try await erase(oldID, in: path, session: session) }
        }
    }

    /// Le message est parti, ou le brouillon n'a plus lieu d'être.
    public static func remove(_ messageID: String, account: AccountConfig, password: String, path: String) async throws {
        try await IMAPSession.withSession(endpoint: account.endpoint) { session in
            try await session.login(username: account.username, password: password)
            try await erase(messageID, in: path, session: session)
        }
    }

    private static func erase(_ messageID: String, in path: String, session: IMAPSession) async throws {
        _ = try await session.select(path)
        let uids = try await session.uids(withMessageID: messageID)
        guard !uids.isEmpty else { return }
        try await session.delete(uids: uids, features: try await session.features())
    }
}
