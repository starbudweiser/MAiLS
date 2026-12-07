import Foundation
import GRDB

/// Une ligne de la boîte « Pièces jointes ».
public struct AttachmentEntry: Sendable, Equatable, Identifiable {
    public var folderID: Int64
    public var uid: UInt32
    /// Rang parmi les pièces jointes du message.
    public var position: Int
    public var name: String
    public var size: Int
    public var fromName: String?
    public var fromEmail: String?
    public var subject: String
    public var sentAt: Int64
    public var id: String { "\(folderID):\(uid):\(position)" }
    public var kind: AttachmentKind { AttachmentKind(filename: name) }
}

public enum AttachmentGroup: Sendable, CaseIterable {
    case all, images, documents, archives

    var kinds: [AttachmentKind] {
        switch self {
        case .all: AttachmentKind.allCases
        case .images: [.image]
        case .documents: [.pdf, .document, .sheet]
        case .archives: [.archive]
        }
    }
}

extension MailStore {
    /// Dossiers couverts par la boîte « Pièces jointes ».
    public static let attachmentRoles = ["inbox", "sent", "archive"]

    /// Messages d'un dossier dont la structure n'a pas encore été lue, les plus récents d'abord.
    public func uidsToScan(folderID: Int64, limit: Int = 200) async throws -> [UInt32] {
        try await pool.read { db in
            try Int64.fetchAll(db, sql: "SELECT uid FROM messages WHERE folder_id = ? AND scanned = 0 ORDER BY uid DESC LIMIT ?",
                               arguments: [folderID, limit]).map { UInt32(truncatingIfNeeded: $0) }
        }
    }

    /// `found` : les pièces par UID ; tous les `uids` sont marqués lus, avec ou sans pièce. `previews` : début du texte trouvé.
    public func saveAttachments(_ found: [UInt32: [AttachmentMeta]], previews: [UInt32: String] = [:], scanned uids: [UInt32], folderID: Int64) async throws {
        try await pool.write { db in
            for uid in uids {
                guard let message = try Int64.fetchOne(db, sql: "SELECT id FROM messages WHERE folder_id = ? AND uid = ?",
                                                       arguments: [folderID, Int64(uid)]) else { continue }
                try db.execute(sql: "DELETE FROM attachments WHERE message = ?", arguments: [message])
                for (position, item) in (found[uid] ?? []).enumerated() {
                    try db.execute(
                        sql: "INSERT INTO attachments(message, position, name, kind, size) VALUES (?, ?, ?, ?, ?)",
                        arguments: [message, position, item.name, AttachmentKind(filename: item.name).rawValue, item.size])
                }
                if let preview = previews[uid] {
                    try db.execute(sql: "UPDATE messages SET scanned = 1, preview = ? WHERE id = ?", arguments: [preview, message])
                } else {
                    try db.execute(sql: "UPDATE messages SET scanned = 1 WHERE id = ?", arguments: [message])
                }
            }
        }
        if !previews.isEmpty { hub.send(folderID) }  // la liste affiche les nouveaux aperçus
    }

    public func attachments(_ group: AttachmentGroup = .all, limit: Int = 500) async throws -> (entries: [AttachmentEntry], total: Int) {
        let kinds = group.kinds.map { String($0.rawValue) }.joined(separator: ",")
        let roles = Self.attachmentRoles.map { "'\($0)'" }.joined(separator: ",")
        let from = """
            FROM attachments a JOIN messages m ON m.id = a.message JOIN folders f ON f.id = m.folder_id
            WHERE m.hidden = 0 AND f.role IN (\(roles)) AND a.kind IN (\(kinds))
            """
        return try await pool.read { db in
            let total = try Int.fetchOne(db, sql: "SELECT COUNT(*) \(from)") ?? 0
            let entries = try Row.fetchAll(db, sql: """
                SELECT m.folder_id, m.uid, a.position, a.name, a.size, m.from_name, m.from_email, m.subject, m.sent_at
                \(from) ORDER BY m.sent_at DESC, m.id DESC, a.position LIMIT ?
                """, arguments: [limit]).map { row in
                AttachmentEntry(
                    folderID: row["folder_id"], uid: UInt32(truncatingIfNeeded: row["uid"] as Int64), position: row["position"],
                    name: row["name"], size: row["size"], fromName: row["from_name"], fromEmail: row["from_email"],
                    subject: row["subject"], sentAt: row["sent_at"])
            }
            return (entries, total)
        }
    }
}

extension MailStore {
    /// Aperçu tiré du message ouvert, s'il manquait (message lu avant la synchro des aperçus, ou partie illisible).
    public func savePreviewIfMissing(folderID: Int64, uid: UInt32, preview: String) async throws {
        try await pool.write { db in
            try db.execute(sql: "UPDATE messages SET preview = ? WHERE folder_id = ? AND uid = ? AND preview IS NULL",
                           arguments: [preview, folderID, Int64(uid)])
        }
        hub.send(folderID)
    }

    /// La ligne d'un message précis (pour y aller depuis la boîte « Pièces jointes » ou une alerte).
    public func summary(folderID: Int64, uid: UInt32) async throws -> MessageSummary? {
        try await pool.read { db in
            try Row.fetchOne(db, sql: """
                SELECT m.folder_id, m.uid, m.subject, m.from_name, m.from_email, m.to_text, m.flags,
                       COALESCE(m.user_verdict, m.verdict, 0) AS verdict, m.thread_id, m.sent_at
                FROM messages m WHERE m.folder_id = ? AND m.uid = ?
                """, arguments: [folderID, Int64(uid)]).map(Self.summary)
        }
    }
}
