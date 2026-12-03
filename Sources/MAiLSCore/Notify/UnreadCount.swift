import Foundation

/// Nombre de non lus des boîtes de réception, par `STATUS` seulement : aucun message lu ni modifié.
public enum UnreadCount {
    /// Lève une erreur si un seul compte ne répond pas : mieux vaut garder l'ancien nombre qu'en afficher un partiel.
    public static func inboxes(_ accounts: [AccountConfig], secrets: any SecretStore) async throws -> Int {
        var total = 0
        for account in accounts {
            guard let password = try secrets.password(for: account.secretKey) else { throw MoteurError.authenticationFailed("") }
            total += try await IMAPSession.withSession(endpoint: account.endpoint) { session in
                try await session.login(username: account.username, password: password)
                return try await session.status("INBOX").unseen
            }
        }
        return total
    }
}
