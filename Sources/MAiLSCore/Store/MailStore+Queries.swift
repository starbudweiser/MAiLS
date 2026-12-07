import Foundation
import GRDB
import Synchronization

/// Diffuse « le dossier X a changé » aux observateurs (interface), sans interrogation périodique.
final class ChangeHub: Sendable {
    private let continuations = Mutex<[UUID: AsyncStream<Int64>.Continuation]>([:])

    func stream() -> AsyncStream<Int64> {
        let id = UUID()
        return AsyncStream(bufferingPolicy: .bufferingNewest(8)) { continuation in
            continuations.withLock { $0[id] = continuation }
            continuation.onTermination = { [weak self] _ in self?.continuations.withLock { _ = $0.removeValue(forKey: id) } }
        }
    }

    func send(_ folderID: Int64) {
        let all = continuations.withLock { Array($0.values) }
        for c in all { c.yield(folderID) }
    }
}

public struct FolderSummary: Sendable, Equatable, Identifiable {
    public var id: Int64
    public var path: String
    public var role: String?
    public var uidValidity: UInt32?
    public var messageCount: Int
    public var unreadCount: Int
    /// Séparateur de hiérarchie du serveur (`/` par défaut).
    public var delimiter: String = "/"
    public var pinned: Bool = false
    /// Vrai quand les compteurs sont réels : dossier synchronisé, ou compteurs lus par `STATUS`. Faux : on ne sait pas encore.
    public var countsKnown: Bool = true

    /// Nom lisible (accents décodés) ; `path` reste le nom brut à envoyer au serveur.
    public var displayPath: String { MailboxText.decode(path) }
}

extension MailStore {
    /// Flux « le dossier d'identifiant X a changé » (ajouts, drapeaux, suppressions).
    public func changes() -> AsyncStream<Int64> { hub.stream() }

    // MARK: Comptes

    public func accounts() async throws -> [AccountConfig] {
        try await pool.read { db in
            try Row.fetchAll(db, sql: "SELECT id, label, host, port, use_tls, username, email, smtp_host, smtp_port, smtp_security FROM accounts ORDER BY id").map { row in
                var config = AccountConfig(
                    id: row["id"], label: row["label"], host: row["host"], port: UInt16(truncatingIfNeeded: row["port"] as Int),
                    useTLS: (row["use_tls"] as Int) != 0, username: row["username"])
                config.email = row["email"]
                if let host: String = row["smtp_host"], let port: Int = row["smtp_port"],
                   let security = (row["smtp_security"] as String?).flatMap(SMTPEndpoint.Security.init) {
                    config.smtp = SMTPEndpoint(host: host, port: UInt16(truncatingIfNeeded: port), security: security)
                }
                return config
            }
        }
    }

    /// Crée ou met à jour un compte (même serveur, port et identifiant = même compte).
    @discardableResult
    public func saveAccount(_ config: AccountConfig) async throws -> AccountConfig {
        try await pool.write { db in
            try db.execute(
                sql: """
                    INSERT INTO accounts(label, host, port, username, use_tls, email, smtp_host, smtp_port, smtp_security)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(host, port, username) DO UPDATE SET label = excluded.label, use_tls = excluded.use_tls,
                        email = excluded.email, smtp_host = excluded.smtp_host, smtp_port = excluded.smtp_port, smtp_security = excluded.smtp_security
                    """,
                arguments: [config.label, config.host, Int(config.port), config.username, config.useTLS ? 1 : 0, config.email,
                            config.smtp?.host, config.smtp.map { Int($0.port) }, config.smtp?.security.rawValue])
            var saved = config
            saved.id = try Int64.fetchOne(
                db, sql: "SELECT id FROM accounts WHERE host = ? AND port = ? AND username = ?",
                arguments: [config.host, Int(config.port), config.username])
            return saved
        }
    }

    /// Supprime le compte et, en cascade, tous ses dossiers et messages locaux (le serveur n'est pas touché).
    public func deleteAccount(id: Int64) async throws {
        try await pool.write { db in try db.execute(sql: "DELETE FROM accounts WHERE id = ?", arguments: [id]) }
    }

    // MARK: Dossiers

    public func folderSummaries(accountID: Int64) async throws -> [FolderSummary] {
        try await pool.read { db in
            try Row.fetchAll(db, sql: """
                SELECT f.id, f.path, f.role, f.uid_validity, f.pinned, f.delimiter, f.last_sync_at, f.status_messages, f.status_unseen,
                       COUNT(m.id) AS total, COALESCE(SUM(CASE WHEN m.flags & 1 = 0 THEN 1 ELSE 0 END), 0) AS unread
                FROM folders f LEFT JOIN messages m ON m.folder_id = f.id AND m.hidden = 0
                WHERE f.account_id = ? GROUP BY f.id
                """, arguments: [accountID]).map { row in
                // Compteurs lus par STATUS : toujours les plus récents quand ils existent (une synchro du dossier les efface,
                // les messages locaux sont alors à jour). Sinon : compteurs locaux si le dossier a été synchronisé.
                let local = (row["last_sync_at"] as Int64?) != nil || (row["total"] as Int) > 0
                let statusMessages: Int? = row["status_messages"]
                let statusUnseen: Int? = row["status_unseen"]
                let delimiter: String? = row["delimiter"]
                let messages: Int = statusMessages ?? (local ? row["total"] : 0)
                let unread: Int = statusMessages != nil ? (statusUnseen ?? 0) : (local ? row["unread"] : 0)
                return FolderSummary(
                    id: row["id"], path: row["path"], role: row["role"], uidValidity: row["uid_validity"],
                    messageCount: messages, unreadCount: unread,
                    delimiter: delimiter ?? "/",
                    pinned: (row["pinned"] as Int) != 0,
                    countsKnown: local || statusMessages != nil)
            }
        }
    }

    // MARK: Liste paginée

    public func count(_ query: MessageQuery) async throws -> Int {
        let wrapped = Self.groups(query) || query.box != nil
        let (inner, args) = Self.listSQL(query, select: wrapped ? "1" : "COUNT(*)",
                                         tail: Self.groups(query) ? Self.groupBy : query.box != nil ? Self.boxGroup : "")
        let sql = wrapped ? "SELECT COUNT(*) FROM (\(inner))" : inner
        return try await pool.read { db in try Int.fetchOne(db, sql: sql, arguments: args) ?? 0 }
    }

    public func page(_ query: MessageQuery, offset: Int, limit: Int) async throws -> [MessageSummary] {
        let grouped = Self.groups(query)
        // Groupé : SQLite rend les colonnes du message qui porte MAX(sent_at), le plus récent de la conversation.
        let columns = "m.folder_id, m.uid, m.subject, m.from_name, m.from_email, m.to_text, m.flags, m.preview, "
            + "COALESCE(m.user_verdict, m.verdict, 0) AS verdict, m.thread_id, "
            + (grouped ? "MAX(m.sent_at) AS sent_at, COUNT(*) AS thread_count, SUM(m.flags & 1 = 0) AS thread_unread" : "m.sent_at")
            + ", (SELECT d.due FROM label_dues d WHERE d.message_id = m.message_id) AS due"
        var order = " ORDER BY m.sent_at DESC, m.id DESC"
        if case .labeled = query.box { order = " ORDER BY due IS NULL, due, m.sent_at DESC, m.id DESC" }
        let tail = (grouped ? Self.groupBy + " ORDER BY sent_at DESC, m.folder_id, m.uid DESC"
                    : (query.box != nil ? Self.boxGroup : "") + order)
            + " LIMIT ? OFFSET ?"
        let (sql, args) = Self.listSQL(query, select: columns, tail: tail, extra: [limit, offset])
        return try await pool.read { db in try Row.fetchAll(db, sql: sql, arguments: args).map(Self.summary) }
    }

    private static let groupBy = " GROUP BY m.folder_id, COALESCE(m.thread_id, m.id)"
    /// Une ligne par message, même s'il est présent dans plusieurs dossiers.
    private static let boxGroup = " GROUP BY COALESCE(m.message_id, m.id)"

    private static func groups(_ query: MessageQuery) -> Bool {
        query.grouped && query.box == nil && query.filter == nil && (query.search?.isEmpty ?? true)
    }

    private static func listSQL(
        _ query: MessageQuery, select: String, tail: String, extra: [any DatabaseValueConvertible] = []
    ) -> (String, StatementArguments) {
        var args: [any DatabaseValueConvertible] = []
        var sql: String
        let search = query.search.flatMap { $0.isEmpty ? nil : $0 }
        if let search, search.needsFullText {
            sql = "SELECT \(select) FROM messages_fts f JOIN messages m ON m.id = f.rowid WHERE messages_fts MATCH ?"
            args.append(search.ftsMatch)
        } else {
            sql = "SELECT \(select) FROM messages m WHERE 1 = 1"
        }
        if let folderID = query.folderID { sql += " AND m.folder_id = ?"; args.append(folderID) }
        if let ids = query.folderIDs {
            // Réception ou Envoyés de tous les comptes. Liste vide : aucun message.
            sql += " AND m.folder_id IN (\(ids.isEmpty ? "NULL" : ids.map { _ in "?" }.joined(separator: ",")))"
            args += ids
        }
        sql += " AND m.hidden = 0"
        switch query.box {
        case .snoozed: sql += " AND \(snoozedClause)"
        case .followUp: sql += " AND \(followUpClause)"
        case .labeled(let label): sql += " AND " + (label?.sqlClause ?? "m.flags & 4 != 0") + " AND \(notBinClause)"
        case nil:
            // Un message reporté quitte les listes jusqu'à son heure ; la recherche, elle, le trouve.
            if search == nil { sql += " AND (m.message_id IS NULL OR NOT \(snoozedClause))" }
        }
        if let filter = query.filter { sql += " AND COALESCE(m.user_verdict, m.verdict) = ?"; args.append(filter.rawValue) }
        if search?.unreadOnly == true { sql += " AND m.flags & 1 = 0" }
        sql += tail
        args += extra
        return (sql, StatementArguments(args))
    }

    static func summary(_ row: Row) -> MessageSummary {
        var summary = MessageSummary(
            uid: UInt32(truncatingIfNeeded: row["uid"] as Int64), subject: row["subject"],
            fromName: row["from_name"], fromEmail: row["from_email"], toText: row["to_text"], sentAt: row["sent_at"],
            flags: MessageFlags(rawValue: row["flags"]), verdict: Verdict(rawValue: row["verdict"]) ?? .normal,
            folderID: row.hasColumn("folder_id") ? row["folder_id"] : nil)
        if row.hasColumn("thread_id") { summary.threadID = row["thread_id"] }
        if row.hasColumn("due") { summary.due = row["due"] }
        if row.hasColumn("preview") { summary.preview = row["preview"] }
        if row.hasColumn("thread_count") {
            summary.threadCount = row["thread_count"]
            // Un seul non lu suffit pour que la ligne le soit.
            if (row["thread_unread"] as Int) > 0 { summary.flags.remove(.seen) }
        }
        return summary
    }
}
