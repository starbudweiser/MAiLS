import Foundation
import GRDB

/// Une personne avec qui l'on échange, tous sujets confondus.
public struct Correspondent: Sendable, Equatable, Identifiable {
    public var email: String
    public var name: String?
    public var latest: ModeMessage
    public var latestIsMine: Bool
    public var unread: Int

    public var id: String { email }
    public var displayName: String { name.flatMap { $0.isEmpty ? nil : $0 } ?? email }
}

public struct People: Sendable, Equatable {
    public var persons: [Correspondent] = []
    /// Lettres, publicités et envois automatiques, regroupés.
    public var others: [ModeMessage] = []
    public var othersUnread: Int { others.filter { !$0.flags.contains(.seen) }.count }

    public init() {}
}

public struct BoardCard: Sendable, Equatable, Identifiable {
    public var message: ModeMessage
    public var mine: Bool
    public var lane: BoardLane

    public var id: String { message.id }
}

/// Les trois modes ne sont que d'autres lectures de la même base : rien ne change sur le serveur.
extension MailStore {
    private static let modeColumns = "m.folder_id, m.uid, m.message_id, m.in_reply_to, m.thread_id, m.subject, m.from_name, m.from_email, "
        + "m.to_text, m.sent_at, m.flags, COALESCE(m.user_verdict, m.verdict, 0) AS verdict, "
        + "(COALESCE(m.bulk, 0) != 0 OR m.unsubscribe_url IS NOT NULL) AS bulk, f.role, "
        + "(SELECT COUNT(*) FROM attachments a WHERE a.message = m.id) AS files"

    private static func modeMessage(_ row: Row) -> ModeMessage {
        ModeMessage(
            folderID: row["folder_id"], uid: UInt32(truncatingIfNeeded: row["uid"] as Int64), messageID: row["message_id"],
            inReplyTo: row["in_reply_to"], threadID: row["thread_id"], subject: row["subject"], fromName: row["from_name"],
            fromEmail: row["from_email"], toText: row["to_text"], sentAt: row["sent_at"], flags: MessageFlags(rawValue: row["flags"]),
            verdict: Verdict(rawValue: row["verdict"]) ?? .normal, bulk: (row["bulk"] as Int) != 0, role: row["role"] ?? "",
            attachmentCount: row["files"])
    }

    /// Les messages visibles (ni rangés ni reportés) de ces dossiers, les plus récents d'abord.
    private static func recent(_ db: Database, folderIDs: [Int64], extra: String = "", limit: Int) throws -> [ModeMessage] {
        guard !folderIDs.isEmpty else { return [] }
        let marks = Array(repeating: "?", count: folderIDs.count).joined(separator: ",")
        let sql = """
            SELECT \(modeColumns) FROM messages m JOIN folders f ON f.id = m.folder_id
            WHERE m.folder_id IN (\(marks)) AND m.hidden = 0 AND (m.message_id IS NULL OR NOT \(snoozedClause)) \(extra)
            ORDER BY m.sent_at DESC, m.id DESC LIMIT ?
            """
        return try Row.fetchAll(db, sql: sql, arguments: StatementArguments(folderIDs + [Int64(limit)])).map(modeMessage)
    }

    /// File du Flux : non lus de la Réception, hors publicités et messages suspects.
    public func fluxQueue(inboxIDs: [Int64], limit: Int = 5000) async throws -> [ModeMessage] {
        try await pool.read { db in
            try Self.recent(db, folderIDs: inboxIDs, extra: "AND m.flags & 1 = 0 AND COALESCE(m.user_verdict, m.verdict, 0) = 0", limit: limit)
        }
    }

    /// Les correspondants, du plus récent au plus ancien. `own` : nos adresses, en minuscules.
    public func people(folderIDs: [Int64], own: Set<String>, limit: Int = 2000) async throws -> People {
        let messages = try await pool.read { db in try Self.recent(db, folderIDs: folderIDs, limit: limit) }
        return Self.people(from: messages, own: own)
    }

    static func people(from messages: [ModeMessage], own: Set<String>) -> People {
        var result = People()
        var index: [String: Int] = [:]
        var seen = Set<String>()
        // Messages reçus de personnes seulement : une adresse à qui l'on a écrit compte aussi.
        for message in messages where message.verdict != .suspect {
            // Le même message rangé dans deux dossiers (Gmail) n'est compté qu'une fois.
            if let id = message.messageID, !seen.insert(id).inserted { continue }
            let from = message.fromEmail?.lowercased() ?? ""
            let mine = message.role == "sent" || own.contains(from)
            let others: [(email: String, name: String?)]
            if mine {
                others = HeaderParser.parseAddresses(message.toText ?? "")
                    .map { ($0.email.lowercased(), $0.name) }.filter { !own.contains($0.0) }
            } else {
                if ModeRules.isImpersonal(message) { result.others.append(message); continue }
                others = from.isEmpty ? [] : [(from, message.fromName)]
            }
            for other in others where !other.email.isEmpty {
                let unread = !mine && !message.flags.contains(.seen) ? 1 : 0
                if let i = index[other.email] {
                    result.persons[i].unread += unread
                    if result.persons[i].name?.isEmpty != false { result.persons[i].name = other.name }
                } else {
                    index[other.email] = result.persons.count
                    result.persons.append(Correspondent(email: other.email, name: other.name, latest: message, latestIsMine: mine, unread: unread))
                }
            }
        }
        return result
    }

    /// Tout l'échange avec une adresse, du plus ancien au plus récent (les `limit` derniers).
    public func exchange(with email: String, folderIDs: [Int64], limit: Int = 60) async throws -> [ModeMessage] {
        let address = email.lowercased()
        guard !folderIDs.isEmpty else { return [] }
        let like = "%" + address.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_") + "%"
        let messages = try await pool.read { db in
            let marks = Array(repeating: "?", count: folderIDs.count).joined(separator: ",")
            let sql = """
                SELECT \(Self.modeColumns) FROM messages m JOIN folders f ON f.id = m.folder_id
                WHERE m.folder_id IN (\(marks)) AND m.hidden = 0
                  AND (lower(m.from_email) = ? OR (f.role = 'sent' AND lower(m.to_text) LIKE ? ESCAPE '\\'))
                ORDER BY m.sent_at DESC, m.id DESC LIMIT ?
                """
            let arguments: [any DatabaseValueConvertible] = folderIDs + [address, like, limit]
            return try Row.fetchAll(db, sql: sql, arguments: StatementArguments(arguments)).map(Self.modeMessage)
        }
        var seen = Set<String>()
        return messages.filter { message in
            // « LIKE » attrape aussi « xa@b.fr » en cherchant « a@b.fr » : on vérifie l'adresse exacte.
            let exact = message.fromEmail?.lowercased() == address
                || HeaderParser.parseAddresses(message.toText ?? "").contains { $0.email.lowercased() == address }
            return exact && (message.messageID.map { seen.insert($0).inserted } ?? true)
        }.reversed()
    }

    /// Une carte par conversation, d'après son dernier message.
    public func board(folderIDs: [Int64], own: Set<String>, now: Date = Date()) async throws -> [BoardCard] {
        let time = Int64(now.timeIntervalSince1970)
        let since = time - ModeRules.boardSpan
        let (messages, chosen) = try await pool.read { db in
            let messages = try Self.recent(db, folderIDs: folderIDs, extra: "AND m.sent_at >= \(since)", limit: 2000)
            var chosen: [String: BoardLane] = [:]
            for row in try Row.fetchAll(db, sql: "SELECT message_id, lane FROM board_moves") {
                chosen[row["message_id"]] = BoardLane(rawValue: row["lane"])
            }
            return (messages, chosen)
        }
        var threads = Set<String>()
        var cards: [BoardCard] = []
        for message in messages {
            guard threads.insert(message.threadID ?? message.id).inserted else { continue }
            let mine = message.role == "sent" || own.contains(message.fromEmail?.lowercased() ?? "")
            guard let lane = ModeRules.lane(for: message, mine: mine, chosen: message.messageID.flatMap { chosen[$0] }, now: time) else { continue }
            cards.append(BoardCard(message: message, mine: mine, lane: lane))
        }
        return cards
    }

    /// La carte glissée dans une colonne : retenu sur ce Mac, par Message-ID. Un nouveau message dans la
    /// conversation reprend la proposition automatique.
    public func setLane(_ lane: BoardLane, messageID: String, at date: Date = Date()) async throws {
        try await pool.write { db in
            try db.execute(sql: "INSERT OR REPLACE INTO board_moves(message_id, lane, at) VALUES (?, ?, ?)",
                           arguments: [messageID, lane.rawValue, Int64(date.timeIntervalSince1970)])
        }
    }
}
