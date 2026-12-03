import Foundation
import GRDB

/// Un message d'une conversation, où qu'il soit dans le compte.
public struct ThreadMessage: Sendable, Equatable, Identifiable {
    public var folderID: Int64
    public var folderPath: String
    public var folderRole: String?
    public var uidValidity: UInt32?
    public var uid: UInt32
    public var fromName: String?
    public var fromEmail: String?
    public var sentAt: Int64
    public var flags: MessageFlags

    public var id: String { "\(folderID)/\(uid)" }
}

extension MailStore {
    /// La conversation dans tout le compte, des plus anciens aux plus récents. La corbeille et les indésirables ne comptent
    /// que si l'on s'y trouve ; un message présent dans deux dossiers n'apparaît qu'une fois, de préférence celui d'ici.
    public func thread(_ threadID: String, accountID: Int64, folderID: Int64) async throws -> [ThreadMessage] {
        try await pool.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT m.folder_id, f.path, f.role, f.uid_validity, m.uid, m.message_id, m.from_name, m.from_email, m.sent_at, m.flags
                FROM messages m JOIN folders f ON f.id = m.folder_id
                WHERE m.thread_id = ? AND f.account_id = ? AND m.hidden = 0
                  AND (m.folder_id = ? OR IFNULL(f.role, '') NOT IN ('trash', 'junk', 'drafts'))
                ORDER BY (m.folder_id = ?) DESC, m.sent_at
                LIMIT 200
                """, arguments: [threadID, accountID, folderID, folderID])
            var seen = Set<String>()
            return rows.compactMap { row -> ThreadMessage? in
                if let messageID: String = row["message_id"], !seen.insert(messageID).inserted { return nil }
                return ThreadMessage(
                    folderID: row["folder_id"], folderPath: row["path"], folderRole: row["role"], uidValidity: row["uid_validity"],
                    uid: UInt32(truncatingIfNeeded: row["uid"] as Int64), fromName: row["from_name"], fromEmail: row["from_email"],
                    sentAt: row["sent_at"], flags: MessageFlags(rawValue: row["flags"]))
            }
            .sorted { $0.sentAt < $1.sentAt }
        }
    }

    /// Les messages de la conversation dans ce dossier : une action sur la ligne regroupée les vise tous.
    public func threadUIDs(_ threadID: String, folderID: Int64) async throws -> [UInt32] {
        try await pool.read { db in
            try Int64.fetchAll(db, sql: "SELECT uid FROM messages WHERE thread_id = ? AND folder_id = ? AND hidden = 0",
                               arguments: [threadID, folderID]).map { UInt32(truncatingIfNeeded: $0) }
        }
    }

    /// Les UID de plusieurs conversations d'un dossier, en une requête (sélection multiple).
    public func threadUIDs(_ threadIDs: [String], folderID: Int64) async throws -> [UInt32] {
        guard !threadIDs.isEmpty, let json = String(data: try JSONEncoder().encode(threadIDs), encoding: .utf8) else { return [] }
        return try await pool.read { db in
            try Int64.fetchAll(db, sql: """
                SELECT uid FROM messages WHERE folder_id = ? AND hidden = 0 AND thread_id IN (SELECT value FROM json_each(?))
                """, arguments: [folderID, json]).map { UInt32(truncatingIfNeeded: $0) }
        }
    }
}
