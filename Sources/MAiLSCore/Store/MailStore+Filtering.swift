import Foundation
import GRDB

/// Ce que MAiLS pense d'un message.
public enum Verdict: Int, Sendable {
    case normal = 0, ad = 1, suspect = 2
}

/// Réglages du filtrage. Au départ MAiLS **signale** ; seuls les expéditeurs bloqués sont déplacés.
public struct FilterSettings: Sendable, Equatable {
    public var detectPhishing = true
    public var disableLinks = true
    public var phishingToJunk = false
    public var detectAds = true
    public var adsOut = false
    /// Chemin du dossier des publicités sorties de la Réception (`nil` : Indésirables).
    public var adsFolder: String?
    public var trustCorrespondents = true
    public var learn = true
    public var blockedAction = BlockAction.junk
    public init() {}
}

/// Un déplacement décidé par le filtrage.
public struct FilterMove: Sendable, Equatable {
    public var folderID: Int64
    public var target: String
    public var uids: [UInt32]
}

public struct FilterDetail: Sendable, Equatable {
    public var verdict: Verdict
    public var reasons: [PhishingReason]
    /// L'utilisateur a tranché lui-même : on ne le contredit plus.
    public var decidedByUser: Bool
    public var unsubscribeURL: String?
    public var unsubscribeOneClick = false
}

public struct FilterStats: Sendable, Equatable {
    public var ads = 0
    public var adSenders = 0
    public var suspects = 0
    public var corrections = 0
    public var trusted = 0
    public init() {}
}

extension MailStore {
    // MARK: Réglages

    public func filterSettings() async throws -> FilterSettings {
        try await pool.read { db in try Self.settings(db) }
    }

    private static func settings(_ db: Database) throws -> FilterSettings {
        var values: [String: String] = [:]
        for row in try Row.fetchAll(db, sql: "SELECT key, value FROM filter_settings") { values[row["key"]] = row["value"] }
        func flag(_ key: String, _ fallback: Bool) -> Bool { values[key].map { $0 == "1" } ?? fallback }
        var s = FilterSettings()
        s.detectPhishing = flag("detectPhishing", true)
        s.disableLinks = flag("disableLinks", true)
        s.phishingToJunk = flag("phishingToJunk", false)
        s.detectAds = flag("detectAds", true)
        s.adsOut = flag("adsOut", false)
        s.adsFolder = values["adsFolder"].flatMap { $0.isEmpty ? nil : $0 }
        s.trustCorrespondents = flag("trustCorrespondents", true)
        s.learn = flag("learn", true)
        s.blockedAction = values["blockedAction"].flatMap(BlockAction.init(rawValue:)) ?? .junk
        return s
    }

    /// Activer un rangement automatique ne déplace que les messages arrivés ensuite.
    public func saveFilterSettings(_ s: FilterSettings, now: Int64 = Int64(Date().timeIntervalSince1970)) async throws {
        try await pool.write { db in
            let old = try Self.settings(db)
            let values: [String: String] = [
                "detectPhishing": s.detectPhishing ? "1" : "0", "disableLinks": s.disableLinks ? "1" : "0",
                "phishingToJunk": s.phishingToJunk ? "1" : "0", "detectAds": s.detectAds ? "1" : "0", "adsOut": s.adsOut ? "1" : "0",
                "adsFolder": s.adsFolder ?? "", "trustCorrespondents": s.trustCorrespondents ? "1" : "0", "learn": s.learn ? "1" : "0",
                "blockedAction": s.blockedAction.rawValue,
            ]
            for (key, value) in values {
                try Self.set(db, key, value)
            }
            if s.phishingToJunk, !old.phishingToJunk { try Self.set(db, "phishingSince", String(now)) }
            if s.adsOut, !old.adsOut { try Self.set(db, "adsSince", String(now)) }
            // Les critères ont changé : tout se réévalue au prochain passage.
            if s.detectPhishing != old.detectPhishing || s.detectAds != old.detectAds
                || s.trustCorrespondents != old.trustCorrespondents || s.learn != old.learn {
                try db.execute(sql: "UPDATE messages SET verdict = NULL, reasons = NULL")
            }
        }
        hub.send(0)
    }

    private static func set(_ db: Database, _ key: String, _ value: String) throws {
        try db.execute(
            sql: "INSERT INTO filter_settings(key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
            arguments: [key, value])
    }

    // MARK: Expéditeurs bloqués

    public func blockedSenders() async throws -> [BlockedSender] {
        try await pool.read { db in try Self.blocked(db) }
    }

    private static func blocked(_ db: Database) throws -> [BlockedSender] {
        try Row.fetchAll(db, sql: "SELECT pattern, name, source, action, created_at FROM blocked_senders ORDER BY created_at DESC, pattern")
            .map { row in
                BlockedSender(
                    pattern: row["pattern"], name: row["name"], source: BlockSource(rawValue: row["source"]) ?? .manual,
                    action: BlockAction(rawValue: row["action"]) ?? .junk, createdAt: row["created_at"])
            }
    }

    /// Bloque des expéditeurs. Les adresses du compte sont ignorées (on ne se bloque pas soi-même). Rend le nombre ajouté.
    @discardableResult
    public func block(_ senders: [BlockedSender], now: Int64 = Int64(Date().timeIntervalSince1970)) async throws -> Int {
        let added = try await pool.write { db -> Int in
            let own = Set(try String.fetchAll(db, sql: "SELECT lower(username) FROM accounts"))
            var added = 0
            for sender in senders {
                guard let pattern = BlockedSender.normalize(sender.pattern), !own.contains(pattern),
                      !own.contains(where: { pattern.hasPrefix("@") && $0.hasSuffix(pattern) }) else { continue }
                try db.execute(
                    sql: """
                        INSERT INTO blocked_senders(pattern, name, source, action, created_at) VALUES (?, ?, ?, ?, ?)
                        ON CONFLICT(pattern) DO NOTHING
                        """,
                    arguments: [pattern, sender.name, sender.source.rawValue, sender.action.rawValue, now])
                if db.changesCount > 0 {
                    added += 1
                    try db.execute(sql: "DELETE FROM trusted_senders WHERE pattern = ?", arguments: [pattern])
                }
            }
            return added
        }
        hub.send(0)
        return added
    }

    public func unblock(_ pattern: String) async throws {
        try await pool.write { db in try db.execute(sql: "DELETE FROM blocked_senders WHERE pattern = ?", arguments: [pattern]) }
        hub.send(0)
    }

    /// Les messages déjà reçus (hors Envoyés, Brouillons, Corbeille, Indésirables) d'un expéditeur, par dossier.
    /// Messages reçus de `pattern` hors Envoyés, Brouillons et Corbeille ; les Indésirables comptent quand on les vide vers
    /// la Corbeille (`includingJunk`).
    public func messagesFrom(_ pattern: String, accountID: Int64, includingJunk: Bool = false) async throws -> [Int64: [UInt32]] {
        guard let normalized = BlockedSender.normalize(pattern) else { return [:] }
        return try await pool.read { db in
            let isDomain = normalized.hasPrefix("@")
            let domain = String(normalized.drop { $0 != "@" }.dropFirst())
            var result: [Int64: [UInt32]] = [:]
            let rows = try Row.fetchAll(db, sql: """
                SELECT m.folder_id, m.uid FROM messages m JOIN folders f ON f.id = m.folder_id
                WHERE f.account_id = ? AND m.hidden = 0 AND IFNULL(f.role, '') NOT IN ('sent', 'drafts', 'trash', ?)
                AND (lower(m.from_email) = ? OR (? AND (lower(m.from_email) LIKE ? OR lower(m.from_email) LIKE ?)))
                """, arguments: [accountID, includingJunk ? "trash" : "junk", normalized, isDomain, "%@" + domain, "%@%." + domain])
            for row in rows {
                result[row["folder_id"], default: []].append(UInt32(truncatingIfNeeded: row["uid"] as Int64))
            }
            return result
        }
    }

    /// Les adresses parmi `patterns` à qui l'utilisateur a écrit depuis `since` (à vérifier avant de les bloquer).
    public func correspondents(among patterns: [String], since: Int64) async throws -> Set<String> {
        try await pool.read { db in
            let known = try Self.recipients(db, since: since)
            return Set(patterns.filter { known.contains($0) })
        }
    }

    private static func recipients(_ db: Database, since: Int64 = 0) throws -> Set<String> {
        var result = Set<String>()
        let cursor = try Row.fetchCursor(db, sql: """
            SELECT m.to_text, m.cc_text FROM messages m JOIN folders f ON f.id = m.folder_id
            WHERE f.role = 'sent' AND m.sent_at >= ?
            """, arguments: [since])
        while let row = try cursor.next() {
            for text in [row["to_text"] as String?, row["cc_text"] as String?].compactMap({ $0 }) {
                for address in HeaderParser.parseAddresses(text) { result.insert(address.email.lowercased()) }
            }
        }
        return result
    }

    // MARK: Confiance et apprentissage

    /// « C'est légitime » / « Ce n'est pas de la publicité » / « C'est de la publicité ».
    public func judge(folderID: Int64, uid: UInt32, as verdict: Verdict) async throws {
        try await pool.write { db in
            guard let row = try Row.fetchOne(
                db, sql: "SELECT subject, from_email, user_verdict FROM messages WHERE folder_id = ? AND uid = ?",
                arguments: [folderID, Int64(uid)]) else { return }
            try db.execute(
                sql: "UPDATE messages SET user_verdict = ? WHERE folder_id = ? AND uid = ?",
                arguments: [verdict.rawValue, folderID, Int64(uid)])
            guard try Self.settings(db).learn, (row["user_verdict"] as Int?) != verdict.rawValue else { return }
            let isAd = verdict == .ad
            for token in BulkClassifier.tokens(subject: row["subject"], fromEmail: row["from_email"]) {
                try db.execute(
                    sql: """
                        INSERT INTO classifier_tokens(token, ads, others) VALUES (?, ?, ?)
                        ON CONFLICT(token) DO UPDATE SET ads = ads + excluded.ads, others = others + excluded.others
                        """,
                    arguments: [token, isAd ? 1 : 0, isAd ? 0 : 1])
            }
            // La ligne vide « » compte les messages de chaque sorte.
            try db.execute(
                sql: """
                    INSERT INTO classifier_tokens(token, ads, others) VALUES ('', ?, ?)
                    ON CONFLICT(token) DO UPDATE SET ads = ads + excluded.ads, others = others + excluded.others
                    """,
                arguments: [isAd ? 1 : 0, isAd ? 0 : 1])
        }
        hub.send(folderID)
    }

    public func forgetLearning() async throws {
        try await pool.write { db in
            try db.execute(sql: "DELETE FROM classifier_tokens")
            try db.execute(sql: "UPDATE messages SET verdict = NULL, reasons = NULL")
        }
        hub.send(0)
    }

    public func trustedSenders() async throws -> [String] {
        try await pool.read { db in try String.fetchAll(db, sql: "SELECT pattern FROM trusted_senders ORDER BY pattern") }
    }

    public func trust(_ pattern: String) async throws {
        guard let normalized = BlockedSender.normalize(pattern) else { return }
        try await pool.write { db in
            try db.execute(sql: "INSERT OR IGNORE INTO trusted_senders(pattern) VALUES (?)", arguments: [normalized])
            try db.execute(sql: "DELETE FROM blocked_senders WHERE pattern = ?", arguments: [normalized])
            try db.execute(sql: "UPDATE messages SET verdict = NULL, reasons = NULL WHERE lower(from_email) = ?", arguments: [normalized])
        }
        hub.send(0)
    }

    public func distrust(_ pattern: String) async throws {
        try await pool.write { db in
            try db.execute(sql: "DELETE FROM trusted_senders WHERE pattern = ?", arguments: [pattern])
            try db.execute(sql: "UPDATE messages SET verdict = NULL, reasons = NULL WHERE lower(from_email) = ?", arguments: [pattern])
        }
        hub.send(0)
    }

    // MARK: Analyse

    /// Messages de la Réception dont les en-têtes de filtrage manquent (synchronisés avant cette version), les plus récents d'abord.
    public func uidsMissingSignals(folderID: Int64, newest: Int = 2000) async throws -> [UInt32] {
        try await pool.read { db in
            try Int64.fetchAll(db, sql: """
                SELECT uid FROM (SELECT uid, signals FROM messages WHERE folder_id = ? ORDER BY uid DESC LIMIT ?) WHERE signals IS NULL
                """, arguments: [folderID, newest]).map { UInt32(truncatingIfNeeded: $0) }
        }
    }

    public func setSignals(_ messages: [StoredMessage], folderID: Int64, uids: Set<UInt32>) async throws {
        try await pool.write { db in
            let trusted = try Self.authServers(db, folderID: folderID)
            var found = Set<UInt32>()
            for m in messages where uids.contains(m.uid) {
                found.insert(m.uid)
                try db.execute(
                    sql: "UPDATE messages SET signals = 1, reply_to = ?, bulk = ?, auth = ?, verdict = NULL, reasons = NULL WHERE folder_id = ? AND uid = ?",
                    arguments: [m.headers.replyTo?.email, m.headers.isBulk ? 1 : 0,
                                AuthResults.parse(m.headers.authentication, trusted: trusted).stored, folderID, Int64(m.uid)])
            }
            // Un message absent de la réponse ne sera pas redemandé sans fin.
            for uid in uids.subtracting(found) {
                try db.execute(sql: "UPDATE messages SET signals = 0 WHERE folder_id = ? AND uid = ?", arguments: [folderID, Int64(uid)])
            }
        }
    }

    static func authServers(_ db: Database, folderID: Int64) throws -> Set<String> {
        let host = try String.fetchOne(
            db, sql: "SELECT a.host FROM accounts a JOIN folders f ON f.account_id = a.id WHERE f.id = ?", arguments: [folderID])
        return AuthResults.trustedServers(forHost: host ?? "")
    }

    /// Juge les messages de la Réception pas encore examinés et rend les déplacements à faire.
    public func runFilter(accountID: Int64, batch: Int = 50_000) async throws -> [FilterMove] {
        let (moves, changed, inbox) = try await pool.write { db -> ([FilterMove], Bool, Int64) in
            guard let inbox = try Int64.fetchOne(
                db, sql: "SELECT id FROM folders WHERE account_id = ? AND role = 'inbox'", arguments: [accountID]) else { return ([], false, 0) }
            let settings = try Self.settings(db)
            let junk = try String.fetchOne(db, sql: "SELECT path FROM folders WHERE account_id = ? AND role = 'junk'", arguments: [accountID])
            let trash = try String.fetchOne(db, sql: "SELECT path FROM folders WHERE account_id = ? AND role = 'trash'", arguments: [accountID])
            var targets: [String: [UInt32]] = [:]
            var moved = Set<UInt32>()
            func move(_ uid: UInt32, to path: String?) {
                guard let path, moved.insert(uid).inserted else { return }
                targets[path, default: []].append(uid)
            }

            // 1. Expéditeurs bloqués : les messages arrivés depuis le blocage.
            let blocked = Dictionary(try Self.blocked(db).map { ($0.pattern, $0) }, uniquingKeysWith: { a, _ in a })
            // Une adresse de confiance (par exemple sortie des Indésirables à la main) passe outre le blocage de son domaine.
            let trustedAddresses = Set(try String.fetchAll(db, sql: "SELECT pattern FROM trusted_senders WHERE pattern NOT LIKE '@%'"))
            if let since = blocked.values.map(\.createdAt).min() {
                for row in try Row.fetchAll(db, sql: """
                    SELECT uid, from_email, internal_at FROM messages
                    WHERE folder_id = ? AND hidden = 0 AND internal_at >= ? AND from_email IS NOT NULL
                    """, arguments: [inbox, since]) {
                    guard !trustedAddresses.contains((row["from_email"] as String? ?? "").lowercased()),
                          let found = BlockedSender.match(row["from_email"], in: blocked), (row["internal_at"] as Int64) >= found.createdAt
                    else { continue }
                    move(UInt32(truncatingIfNeeded: row["uid"] as Int64), to: found.action == .trash ? trash : junk)
                }
            }
            // Le serveur range souvent lui-même ces messages dans les Indésirables : ceux d'un blocage « Corbeille » y sont repris.
            var fromJunk: [FilterMove] = []
            if let trash, let junkID = try Int64.fetchOne(
                db, sql: "SELECT id FROM folders WHERE account_id = ? AND role = 'junk'", arguments: [accountID]),
               let since = blocked.values.filter({ $0.action == .trash }).map(\.createdAt).min() {
                var uids: [UInt32] = []
                for row in try Row.fetchAll(db, sql: """
                    SELECT uid, from_email, internal_at FROM messages
                    WHERE folder_id = ? AND hidden = 0 AND internal_at >= ? AND from_email IS NOT NULL
                    """, arguments: [junkID, since]) {
                    guard !trustedAddresses.contains((row["from_email"] as String? ?? "").lowercased()),
                          let found = BlockedSender.match(row["from_email"], in: blocked), found.action == .trash,
                          (row["internal_at"] as Int64) >= found.createdAt
                    else { continue }
                    uids.append(UInt32(truncatingIfNeeded: row["uid"] as Int64))
                }
                if !uids.isEmpty { fromJunk.append(FilterMove(folderID: junkID, target: trash, uids: uids.sorted())) }
            }

            // 2. Analyse des messages jamais examinés.
            let rows = try Row.fetchAll(db, sql: """
                SELECT id, uid, subject, from_name, from_email, reply_to, auth, bulk, unsubscribe_url, sent_at, internal_at, user_verdict
                FROM messages WHERE folder_id = ? AND verdict IS NULL ORDER BY uid DESC LIMIT ?
                """, arguments: [inbox, batch])
            guard !rows.isEmpty else {
                return (targets.map { FilterMove(folderID: inbox, target: $0.key, uids: $0.value.sorted()) } + fromJunk, false, inbox)
            }
            let written = settings.trustCorrespondents ? try Self.recipients(db) : []
            let accepted = Set(try String.fetchAll(db, sql: "SELECT pattern FROM trusted_senders"))
            let model = settings.learn ? try Self.model(db) : nil
            let phishingSince = try Int64.fetchOne(db, sql: "SELECT CAST(value AS INTEGER) FROM filter_settings WHERE key = 'phishingSince'") ?? .max
            let adsSince = try Int64.fetchOne(db, sql: "SELECT CAST(value AS INTEGER) FROM filter_settings WHERE key = 'adsSince'") ?? .max
            let earliest = try db.cachedStatement(sql: "SELECT MIN(sent_at) FROM messages WHERE from_email = ?")
            let encoder = JSONEncoder()

            for row in rows {
                let email: String? = row["from_email"]
                let address = email?.lowercased() ?? ""
                let subject: String = row["subject"]
                let uid = UInt32(truncatingIfNeeded: row["uid"] as Int64)
                let auth = AuthResults(stored: row["auth"] ?? "")
                let isAccepted = accepted.contains(address) || accepted.contains("@" + (MailDomain.ofAddress(address) ?? ""))
                let isKnown = written.contains(address)
                var verdict = Verdict.normal
                var reasons: [PhishingReason] = []
                // Un correspondant connu reste fiable tant que son authentification n'échoue pas.
                if settings.detectPhishing, !isAccepted, !(isKnown && !auth.dmarcFailed) {
                    let first = try email.flatMap { try Int64.fetchOne(earliest, arguments: [$0]) }.map { $0 >= (row["sent_at"] as Int64) } ?? false
                    reasons = PhishingScorer.headerReasons(
                        fromName: row["from_name"], fromEmail: email, replyTo: row["reply_to"], subject: subject, auth: auth, firstContact: first)
                    if PhishingScorer.isSuspect(reasons) { verdict = .suspect }
                }
                if verdict == .normal, settings.detectAds, !isAccepted, !isKnown,
                   BulkClassifier.isAd(
                       bulk: (row["bulk"] as Int? ?? 0) != 0 || (row["unsubscribe_url"] as String?) != nil,
                       subject: subject, fromEmail: email, model: model) {
                    verdict = .ad
                }
                let json = reasons.isEmpty ? nil : String(data: try encoder.encode(reasons), encoding: .utf8)
                try db.execute(sql: "UPDATE messages SET verdict = ?, reasons = ? WHERE id = ?", arguments: [verdict.rawValue, json, row["id"] as Int64])

                guard (row["user_verdict"] as Int?) == nil else { continue }
                let arrived: Int64 = row["internal_at"]
                if verdict == .suspect, settings.phishingToJunk, arrived >= phishingSince, PhishingScorer.isCertain(reasons) {
                    move(uid, to: junk)
                } else if verdict == .ad, settings.adsOut, arrived >= adsSince {
                    move(uid, to: settings.adsFolder ?? junk)
                }
            }
            return (targets.map { FilterMove(folderID: inbox, target: $0.key, uids: $0.value.sorted()) } + fromJunk, true, inbox)
        }
        if changed { hub.send(inbox) }
        return moves
    }

    private static func model(_ db: Database) throws -> BulkClassifier.Model {
        var model = BulkClassifier.Model()
        for row in try Row.fetchAll(db, sql: "SELECT token, ads, others FROM classifier_tokens") {
            let token: String = row["token"]
            if token.isEmpty { model.ads = row["ads"]; model.others = row["others"] }
            else { model.words[token] = (row["ads"], row["others"]) }
        }
        return model
    }

    /// À l'ouverture d'un message : ajoute les indices du corps (liens, pièces jointes) à ceux des en-têtes.
    public func addBodyReasons(_ body: [PhishingReason], folderID: Int64, uid: UInt32) async throws {
        let changed = try await pool.write { db -> Bool in
            let settings = try Self.settings(db)
            guard settings.detectPhishing, !body.isEmpty,
                  let row = try Row.fetchOne(
                      db, sql: "SELECT verdict, reasons, user_verdict, from_email FROM messages WHERE folder_id = ? AND uid = ?",
                      arguments: [folderID, Int64(uid)]),
                  (row["user_verdict"] as Int?) == nil else { return false }
            let address = (row["from_email"] as String?)?.lowercased() ?? ""
            if try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM trusted_senders WHERE pattern = ?", arguments: [address]) ?? 0 > 0 { return false }
            var reasons = Self.decode(row["reasons"])
            let known = Set(reasons.map(\.code))
            let new = body.filter { !known.contains($0.code) }
            guard !new.isEmpty else { return false }
            reasons += new
            let verdict = PhishingScorer.isSuspect(reasons) ? Verdict.suspect.rawValue : (row["verdict"] as Int? ?? 0)
            try db.execute(
                sql: "UPDATE messages SET verdict = ?, reasons = ? WHERE folder_id = ? AND uid = ?",
                arguments: [verdict, String(data: try JSONEncoder().encode(reasons), encoding: .utf8), folderID, Int64(uid)])
            return true
        }
        if changed { hub.send(folderID) }
    }

    private static func decode(_ json: String?) -> [PhishingReason] {
        guard let data = json?.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([PhishingReason].self, from: data)) ?? []
    }

    public func filterDetail(folderID: Int64, uid: UInt32) async throws -> FilterDetail? {
        try await pool.read { db in
            guard let row = try Row.fetchOne(
                db, sql: "SELECT verdict, user_verdict, reasons, unsubscribe_url, unsubscribe_one_click FROM messages WHERE folder_id = ? AND uid = ?",
                arguments: [folderID, Int64(uid)]) else { return nil }
            let user: Int? = row["user_verdict"]
            return FilterDetail(
                verdict: Verdict(rawValue: user ?? row["verdict"] ?? 0) ?? .normal, reasons: Self.decode(row["reasons"]),
                decidedByUser: user != nil, unsubscribeURL: row["unsubscribe_url"],
                unsubscribeOneClick: (row["unsubscribe_one_click"] as Int? ?? 0) != 0)
        }
    }

    public func filterStats(accountID: Int64) async throws -> FilterStats {
        try await pool.read { db in
            var stats = FilterStats()
            let row = try Row.fetchOne(db, sql: """
                SELECT COALESCE(SUM(COALESCE(m.user_verdict, m.verdict) = 1), 0) AS ads,
                       COUNT(DISTINCT CASE WHEN COALESCE(m.user_verdict, m.verdict) = 1 THEN lower(m.from_email) END) AS senders,
                       COALESCE(SUM(COALESCE(m.user_verdict, m.verdict) = 2), 0) AS suspects
                FROM messages m JOIN folders f ON f.id = m.folder_id
                WHERE f.account_id = ? AND f.role = 'inbox' AND m.hidden = 0
                """, arguments: [accountID])
            if let row { stats.ads = row["ads"]; stats.adSenders = row["senders"]; stats.suspects = row["suspects"] }
            stats.corrections = try Int.fetchOne(db, sql: "SELECT ads + others FROM classifier_tokens WHERE token = ''") ?? 0
            stats.trusted = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM trusted_senders") ?? 0
            return stats
        }
    }
}
