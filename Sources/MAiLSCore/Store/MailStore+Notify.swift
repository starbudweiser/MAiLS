import Foundation
import GRDB

extension MailStore {
    /// Messages non lus de la Réception arrivés depuis `since` et jugés normaux : ni suspects, ni publicités,
    /// ni rangés (expéditeur bloqué).
    public func incoming(accountID: Int64, since: Int64, limit: Int = 20) async throws -> [IncomingMail] {
        try await pool.read { db in
            try Row.fetchAll(db, sql: """
                SELECT m.folder_id, m.uid, m.from_name, m.from_email, m.subject
                FROM messages m JOIN folders f ON f.id = m.folder_id
                WHERE f.account_id = ? AND f.role = 'inbox' AND m.hidden = 0 AND m.internal_at >= ?
                  AND (m.flags & ?) = 0 AND m.verdict IS NOT NULL AND COALESCE(m.user_verdict, m.verdict) = 0
                ORDER BY m.uid DESC LIMIT ?
                """, arguments: [accountID, since, MessageFlags.seen.rawValue, limit])
                .map { row in
                    IncomingMail(folderID: row["folder_id"], uid: UInt32(truncatingIfNeeded: row["uid"] as Int64),
                                 fromName: row["from_name"], fromEmail: row["from_email"], subject: row["subject"])
                }
        }
    }

    /// Date du désabonnement demandé à cet expéditeur.
    public func unsubscribedDate(sender: String) async throws -> Date? {
        try await pool.read { db in
            try Int64.fetchOne(db, sql: "SELECT at FROM unsubscribed WHERE sender = ?", arguments: [sender.lowercased()])
                .map { Date(timeIntervalSince1970: TimeInterval($0)) }
        }
    }

    public func recordUnsubscribed(sender: String, at date: Date = Date()) async throws {
        try await pool.write { db in
            try db.execute(sql: "INSERT OR REPLACE INTO unsubscribed(sender, at) VALUES (?, ?)",
                           arguments: [sender.lowercased(), Int64(date.timeIntervalSince1970)])
        }
    }
}
