import Foundation
import GRDB

public struct SortStats: Sendable, Equatable {
    public var messages = 0
    public var folders = 0
    public init(messages: Int = 0, folders: Int = 0) {
        self.messages = messages
        self.folders = folders
    }
}

extension MailStore {
    /// Remplace ce qu'on sait d'un dossier : un nouvel apprentissage ne compte jamais deux fois.
    public func learn(folder: String, accountID: Int64, samples: [SortSample]) async throws {
        try await pool.write { db in
            try db.execute(sql: "DELETE FROM sort_features WHERE account_id = ? AND folder = ?", arguments: [accountID, folder])
            try db.execute(sql: "DELETE FROM sort_folders WHERE account_id = ? AND folder = ?", arguments: [accountID, folder])
            try Self.add(db, folder: folder, accountID: accountID, samples: samples, sign: 1)
        }
    }

    /// Un classement fait par l'utilisateur (`sign` = -1 pour l'oublier après une annulation).
    public func learnMove(_ sample: SortSample, to folder: String, accountID: Int64, sign: Int = 1) async throws {
        try await pool.write { db in try Self.add(db, folder: folder, accountID: accountID, samples: [sample], sign: sign) }
    }

    private static func add(_ db: Database, folder: String, accountID: Int64, samples: [SortSample], sign: Int) throws {
        guard !samples.isEmpty else { return }
        var totals: [String: Int] = [:]
        for sample in samples { for feature in sample.features { totals[feature, default: 0] += sign } }
        let upsert = try db.cachedStatement(sql: """
            INSERT INTO sort_features(account_id, folder, feature, count) VALUES (?, ?, ?, ?)
            ON CONFLICT(account_id, folder, feature) DO UPDATE SET count = count + excluded.count
            """)
        for (feature, n) in totals { try upsert.execute(arguments: [accountID, folder, feature, n]) }
        try db.execute(sql: """
            INSERT INTO sort_folders(account_id, folder, messages) VALUES (?, ?, ?)
            ON CONFLICT(account_id, folder) DO UPDATE SET messages = messages + excluded.messages
            """, arguments: [accountID, folder, sign * samples.count])
        try db.execute(sql: "DELETE FROM sort_features WHERE account_id = ? AND count <= 0", arguments: [accountID])
        try db.execute(sql: "DELETE FROM sort_folders WHERE account_id = ? AND messages <= 0", arguments: [accountID])
    }

    /// Les messages déjà présents sur ce Mac, dans les dossiers donnés (les plus récents de chacun).
    public func localSamples(folderID: Int64, limit: Int = 500) async throws -> [SortSample] {
        try await pool.read { db in
            try Row.fetchAll(db, sql: "SELECT from_email, list_id, subject FROM messages WHERE folder_id = ? AND hidden = 0 ORDER BY sent_at DESC LIMIT ?",
                             arguments: [folderID, limit])
                .map { SortSample(sender: $0["from_email"], listID: $0["list_id"], subject: $0["subject"]) }
        }
    }

    public func sortStats(accountID: Int64) async throws -> SortStats {
        try await pool.read { db in
            let row = try Row.fetchOne(db, sql: "SELECT COALESCE(SUM(messages), 0) AS m, COUNT(*) AS f FROM sort_folders WHERE account_id = ?", arguments: [accountID])
            return SortStats(messages: row?["m"] ?? 0, folders: row?["f"] ?? 0)
        }
    }

    public func forgetSorting(accountID: Int64) async throws {
        try await pool.write { db in
            try db.execute(sql: "DELETE FROM sort_features WHERE account_id = ?", arguments: [accountID])
            try db.execute(sql: "DELETE FROM sort_folders WHERE account_id = ?", arguments: [accountID])
        }
    }

    /// Ce que le message choisi porte (`nil` s'il n'est plus là). Synchrone : un menu s'ouvre tout de suite.
    public func sortSample(folderID: Int64, uid: UInt32) throws -> SortSample? {
        try pool.read { db in
            try Row.fetchOne(db, sql: "SELECT from_email, list_id, subject FROM messages WHERE folder_id = ? AND uid = ?", arguments: [folderID, Int64(uid)])
                .map { SortSample(sender: $0["from_email"], listID: $0["list_id"], subject: $0["subject"]) }
        }
    }

    /// Dossiers proposés pour un message, parmi ceux qui sont permis.
    public func sortSuggestions(_ sample: SortSample, accountID: Int64, allowed: Set<String>) throws -> [SortSuggestion] {
        let features = sample.features
        guard !features.isEmpty else { return [] }
        let counts = try pool.read { db -> [String: [String: Int]] in
            var out: [String: [String: Int]] = [:]
            let marks = Array(repeating: "?", count: features.count).joined(separator: ",")
            var arguments: [any DatabaseValueConvertible] = [accountID]
            arguments += features
            for row in try Row.fetchAll(db, sql: "SELECT folder, feature, count FROM sort_features WHERE account_id = ? AND feature IN (\(marks))",
                                        arguments: StatementArguments(arguments)) {
                let folder: String = row["folder"]
                if allowed.contains(folder) { out[row["feature"], default: [:]][folder] = row["count"] }
            }
            return out
        }
        return FolderSorter.suggest(features: features, counts: counts)
    }
}
