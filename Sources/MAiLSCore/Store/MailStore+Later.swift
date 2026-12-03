import Foundation
import GRDB

/// « Reporter » et « À relancer » : notés sur ce Mac seulement, le serveur ne change pas.
extension MailStore {
    /// Les Message-ID de ces messages (un message sans identifiant ne peut pas être reporté).
    public func messageIDs(folderID: Int64, uids: [UInt32]) async throws -> [String] {
        guard !uids.isEmpty else { return [] }
        return try await pool.read { db in
            let marks = Array(repeating: "?", count: uids.count).joined(separator: ",")
            let arguments: [Int64] = [folderID] + uids.map { Int64($0) }
            return try String.fetchAll(db, sql: "SELECT message_id FROM messages WHERE folder_id = ? AND uid IN (\(marks)) AND message_id IS NOT NULL",
                                       arguments: StatementArguments(arguments))
        }
    }

    public func snooze(_ messageIDs: [String], until: Date) async throws {
        try await pool.write { db in
            for id in messageIDs {
                try db.execute(sql: "INSERT OR REPLACE INTO snoozes(message_id, until) VALUES (?, ?)",
                               arguments: [id, Int64(until.timeIntervalSince1970)])
            }
        }
    }

    public func unsnooze(_ messageIDs: [String]) async throws {
        try await pool.write { db in
            for id in messageIDs { try db.execute(sql: "DELETE FROM snoozes WHERE message_id = ?", arguments: [id]) }
        }
    }

    /// Oublie les reports arrivés à échéance et rend leur nombre : les messages sont de retour.
    public func wakeSnoozed(now: Date = Date()) async throws -> Int {
        try await pool.write { db in
            try db.execute(sql: "DELETE FROM snoozes WHERE until <= ?", arguments: [Int64(now.timeIntervalSince1970)])
            return db.changesCount
        }
    }

    public func followUp(_ messageID: String, due: Date) async throws {
        try await pool.write { db in
            try db.execute(sql: "INSERT OR REPLACE INTO followups(message_id, due) VALUES (?, ?)",
                           arguments: [messageID, Int64(due.timeIntervalSince1970)])
        }
    }

    public func cancelFollowUp(_ messageIDs: [String]) async throws {
        try await pool.write { db in
            for id in messageIDs { try db.execute(sql: "DELETE FROM followups WHERE message_id = ?", arguments: [id]) }
        }
    }

    /// Nombre de messages reportés, et de messages à relancer (échéance passée, aucune réponse reçue ni envoyée).
    public func laterCounts() async throws -> (snoozed: Int, followUp: Int) {
        try await pool.read { db in
            let snoozed = try Int.fetchOne(db, sql: "SELECT COUNT(DISTINCT m.message_id) FROM messages m WHERE m.hidden = 0 AND \(Self.snoozedClause)") ?? 0
            let due = try Int.fetchOne(db, sql: "SELECT COUNT(DISTINCT m.message_id) FROM messages m WHERE m.hidden = 0 AND \(Self.followUpClause)") ?? 0
            return (snoozed, due)
        }
    }

    static let snoozedClause = "m.message_id IN (SELECT message_id FROM snoozes WHERE until > CAST(strftime('%s','now') AS INTEGER))"
    static let followUpClause = "m.message_id IN (SELECT f.message_id FROM followups f WHERE f.due <= CAST(strftime('%s','now') AS INTEGER) "
        + "AND NOT EXISTS (SELECT 1 FROM messages r WHERE r.in_reply_to = f.message_id))"

    /// Les correspondants dont le nom ou l'adresse contient la saisie, les plus fréquents d'abord.
    public func contacts(matching text: String, limit: Int = 5) async throws -> [MailAddress] {
        let needle = text.trimmingCharacters(in: .whitespaces)
        guard needle.count >= 2 else { return [] }
        let like = "%" + needle.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_") + "%"
        return try await pool.read { db in
            try Row.fetchAll(db, sql: """
                SELECT from_email, MAX(from_name) AS name FROM messages
                WHERE from_email LIKE ? ESCAPE '\\' OR from_name LIKE ? ESCAPE '\\'
                GROUP BY lower(from_email) ORDER BY COUNT(*) DESC LIMIT ?
                """, arguments: [like, like, limit]).compactMap { row in
                (row["from_email"] as String?).map { MailAddress(name: row["name"], email: $0) }
            }
        }
    }
}
