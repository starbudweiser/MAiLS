import Foundation
import GRDB

/// Une action de l'utilisateur sur des messages.
public enum MailAction: Sendable, Equatable {
    case seen(Bool)
    case flagged(Bool)
    /// Étiquette d'action (drapeau et couleur d'Apple Mail) ; `nil` la retire.
    case label(FlagLabel?)
    /// Déplacement vers un autre dossier (chemin brut du serveur) : archiver, corbeille, retour en Réception…
    case move(to: String)
    /// Effacement définitif, depuis la Corbeille ou les Indésirables seulement.
    case delete
}

/// Une action enregistrée, pas encore confirmée par le serveur.
public struct PendingOp: Sendable, Equatable, Identifiable {
    public var id: Int64
    public var folderID: Int64
    public var folderPath: String
    public var uidValidity: UInt32
    public var uid: UInt32
    public var action: MailAction
}

/// File des actions : **locale d'abord** (l'interface change tout de suite), puis rejouée vers le serveur.
/// Une action est annulable tant qu'elle n'a pas été prise en charge ; refusée par le serveur, elle est défaite.
extension MailStore {
    /// Enregistre l'action et l'applique ici. Rend les identifiants créés (vide : rien à faire).
    @discardableResult
    public func enqueue(
        _ action: MailAction, accountID: Int64, folderID: Int64, uids: [UInt32], notBefore: Date = Date()
    ) async throws -> [Int64] {
        let ids = try await pool.write { db -> [Int64] in
            guard let folder = try Row.fetchOne(
                db, sql: "SELECT path, uid_validity FROM folders WHERE id = ? AND account_id = ?", arguments: [folderID, accountID]),
                let validity = folder["uid_validity"] as Int64?
            else { return [] }  // dossier jamais synchronisé : ses UID ne sont pas fiables
            if case .move(let target) = action {
                guard target != folder["path"] as String,
                      try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM folders WHERE account_id = ? AND path = ?", arguments: [accountID, target]) == 1
                else { return [] }
            }
            // Garde-fou : ailleurs que dans la Corbeille et les Indésirables, rien ne s'efface.
            if action == .delete, try Int.fetchOne(
                db, sql: "SELECT COUNT(*) FROM folders WHERE id = ? AND role IN ('trash', 'junk')", arguments: [folderID]) != 1 { return [] }
            var created: [Int64] = []
            for uid in uids {
                guard let message = try Row.fetchOne(
                    db, sql: "SELECT flags FROM messages WHERE folder_id = ? AND uid = ? AND hidden = 0", arguments: [folderID, Int64(uid)])
                else { continue }
                let flags: Int = message["flags"]
                let kind: String
                var value = 0
                var target: String?
                switch action {
                case .seen(let on), .flagged(let on):
                    let bit = action.flag.rawValue
                    guard (flags & bit != 0) != on else { continue }  // déjà dans cet état
                    kind = action.kind
                    value = on ? 1 : 0
                    // Une demande contraire pas encore partie s'annule avec celle-ci : rien à envoyer.
                    try db.execute(
                        sql: "DELETE FROM pending_ops WHERE folder_id = ? AND uid = ? AND kind = ? AND claimed = 0",
                        arguments: [folderID, Int64(uid), kind])
                    let cancelled = db.changesCount > 0
                    try db.execute(
                        sql: "UPDATE messages SET flags = ? WHERE folder_id = ? AND uid = ?",
                        arguments: [on ? flags | bit : flags & ~bit, folderID, Int64(uid)])
                    if cancelled { continue }
                case .label(let label):
                    let current = MessageFlags(rawValue: flags).label
                    guard current != label else { continue }
                    kind = action.kind
                    value = label?.rawValue ?? 0
                    // L'état d'avant la première demande pas encore partie : c'est lui que l'annulation rendra.
                    let earlier = try String.fetchOne(
                        db, sql: "SELECT target FROM pending_ops WHERE folder_id = ? AND uid = ? AND kind = 'label' AND claimed = 0 ORDER BY id LIMIT 1",
                        arguments: [folderID, Int64(uid)])
                    let prior = earlier.flatMap { Int($0) } ?? current?.rawValue ?? 0
                    try db.execute(
                        sql: "DELETE FROM pending_ops WHERE folder_id = ? AND uid = ? AND kind = 'label' AND claimed = 0",
                        arguments: [folderID, Int64(uid)])
                    try db.execute(
                        sql: "UPDATE messages SET flags = ? WHERE folder_id = ? AND uid = ?",
                        arguments: [MessageFlags(rawValue: flags).with(label: label).rawValue, folderID, Int64(uid)])
                    if prior == value { continue }
                    target = String(prior)
                case .move(let path):
                    kind = action.kind
                    target = path
                    try db.execute(sql: "UPDATE messages SET hidden = 1 WHERE folder_id = ? AND uid = ?", arguments: [folderID, Int64(uid)])
                case .delete:
                    kind = action.kind
                    try db.execute(sql: "UPDATE messages SET hidden = 1 WHERE folder_id = ? AND uid = ?", arguments: [folderID, Int64(uid)])
                }
                try db.execute(
                    sql: """
                        INSERT INTO pending_ops(account_id, folder_id, uid_validity, uid, kind, value, target, not_before)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [accountID, folderID, validity, Int64(uid), kind, value, target, notBefore.timeIntervalSince1970])
                created.append(db.lastInsertedRowID)
            }
            return created
        }
        hub.send(folderID)
        return ids
    }

    /// Annule les actions pas encore prises en charge. Rend le nombre d'actions défaites.
    @discardableResult
    public func cancelOps(_ ids: [Int64]) async throws -> Int {
        try await undo(ids, includingClaimed: false)
    }

    /// Le serveur a refusé : on défait ici.
    public func failOps(_ ids: [Int64]) async throws {
        _ = try await undo(ids, includingClaimed: true)
    }

    private func undo(_ ids: [Int64], includingClaimed: Bool) async throws -> Int {
        let (count, folders) = try await pool.write { db -> (Int, Set<Int64>) in
            var count = 0
            var folders: Set<Int64> = []
            // De la plus récente à la plus ancienne, pour revenir à l'état d'origine.
            for id in ids.sorted(by: >) {
                guard let op = try Row.fetchOne(db, sql: "SELECT folder_id, uid, kind, value, target, claimed FROM pending_ops WHERE id = ?", arguments: [id]),
                      includingClaimed || (op["claimed"] as Int) == 0
                else { continue }
                let folder: Int64 = op["folder_id"]
                let uid: Int64 = op["uid"]
                if ["move", "delete"].contains(op["kind"] as String) {
                    try db.execute(sql: "UPDATE messages SET hidden = 0 WHERE folder_id = ? AND uid = ?", arguments: [folder, uid])
                } else if op["kind"] as String == "label" {
                    try Self.setLabel(db, folderID: folder, uid: uid, raw: (op["target"] as String?).flatMap { Int($0) } ?? 0)
                } else {
                    let bit = (op["kind"] as String == "seen" ? MessageFlags.seen : .flagged).rawValue
                    let wasOn = (op["value"] as Int) == 0
                    try db.execute(
                        sql: wasOn ? "UPDATE messages SET flags = flags | ? WHERE folder_id = ? AND uid = ?"
                            : "UPDATE messages SET flags = flags & ~? WHERE folder_id = ? AND uid = ?",
                        arguments: [bit, folder, uid])
                }
                try db.execute(sql: "DELETE FROM pending_ops WHERE id = ?", arguments: [id])
                folders.insert(folder)
                count += 1
            }
            return (count, folders)
        }
        folders.forEach { hub.send($0) }
        return count
    }

    /// Prend en charge les actions arrivées à échéance (elles ne sont plus annulables), dans l'ordre de demande.
    public func claimDueOps(accountID: Int64, now: Date = Date()) async throws -> [PendingOp] {
        try await pool.write { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT o.id, o.folder_id, f.path, o.uid_validity, o.uid, o.kind, o.value, o.target
                FROM pending_ops o JOIN folders f ON f.id = o.folder_id
                WHERE o.account_id = ? AND o.claimed = 0 AND o.not_before <= ? ORDER BY o.id
                """, arguments: [accountID, now.timeIntervalSince1970])
            return try rows.map { row in
                try db.execute(sql: "UPDATE pending_ops SET claimed = 1 WHERE id = ?", arguments: [row["id"] as Int64])
                let raw: Int = row["value"]
                let value = raw != 0
                let action: MailAction = switch row["kind"] as String {
                case "label": .label(FlagLabel(rawValue: raw))
                case "seen": .seen(value)
                case "flagged": .flagged(value)
                case "delete": .delete
                default: .move(to: row["target"] ?? "")
                }
                return PendingOp(
                    id: row["id"], folderID: row["folder_id"], folderPath: row["path"],
                    uidValidity: UInt32(truncatingIfNeeded: row["uid_validity"] as Int64),
                    uid: UInt32(truncatingIfNeeded: row["uid"] as Int64), action: action)
            }
        }
    }

    /// Le serveur a confirmé : un message effacé ou déplacé quitte la base (la synchro de la destination le fera réapparaître).
    public func completeOps(_ ops: [PendingOp]) async throws {
        try await pool.write { db in
            for op in ops {
                var gone = op.action == .delete
                if case .move = op.action { gone = true }
                if gone {
                    try db.execute(sql: "DELETE FROM messages WHERE folder_id = ? AND uid = ?", arguments: [op.folderID, Int64(op.uid)])
                }
                try db.execute(sql: "DELETE FROM pending_ops WHERE id = ?", arguments: [op.id])
            }
        }
        Set(ops.map(\.folderID)).forEach { hub.send($0) }
    }

    /// Connexion perdue ou appli relancée : les actions prises en charge seront rejouées (les commandes sont sans effet si déjà faites).
    public func releaseOps(accountID: Int64) async throws {
        try await pool.write { db in try db.execute(sql: "UPDATE pending_ops SET claimed = 0 WHERE account_id = ?", arguments: [accountID]) }
    }

    public func nextOpDate(accountID: Int64) async throws -> Date? {
        try await pool.read { db in
            try Double.fetchOne(db, sql: "SELECT MIN(not_before) FROM pending_ops WHERE account_id = ? AND claimed = 0", arguments: [accountID])
                .map(Date.init(timeIntervalSince1970:))
        }
    }

    public func pendingOpCount(accountID: Int64) async throws -> Int {
        try await pool.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM pending_ops WHERE account_id = ?", arguments: [accountID]) ?? 0
        }
    }

    /// Après une synchro, les drapeaux demandés mais pas encore confirmés restent affichés.
    static func reapplyPendingFlags(_ db: Database, folderID: Int64) throws {
        let rows = try Row.fetchAll(
            db, sql: "SELECT uid, kind, value FROM pending_ops WHERE folder_id = ? AND kind NOT IN ('move', 'delete') ORDER BY id", arguments: [folderID])
        for row in rows {
            if row["kind"] as String == "label" {
                try setLabel(db, folderID: folderID, uid: row["uid"], raw: row["value"])
                continue
            }
            let bit = (row["kind"] as String == "seen" ? MessageFlags.seen : .flagged).rawValue
            try db.execute(
                sql: (row["value"] as Int) != 0 ? "UPDATE messages SET flags = flags | ? WHERE folder_id = ? AND uid = ?"
                    : "UPDATE messages SET flags = flags & ~? WHERE folder_id = ? AND uid = ?",
                arguments: [bit, folderID, row["uid"] as Int64])
        }
    }

    private static func setLabel(_ db: Database, folderID: Int64, uid: Int64, raw: Int) throws {
        guard let flags = try Int.fetchOne(db, sql: "SELECT flags FROM messages WHERE folder_id = ? AND uid = ?", arguments: [folderID, uid]) else { return }
        try db.execute(sql: "UPDATE messages SET flags = ? WHERE folder_id = ? AND uid = ?",
                       arguments: [MessageFlags(rawValue: flags).with(label: FlagLabel(rawValue: raw)).rawValue, folderID, uid])
    }
}

extension MailAction {
    var kind: String {
        switch self {
        case .seen: "seen"
        case .flagged: "flagged"
        case .label: "label"
        case .move: "move"
        case .delete: "delete"
        }
    }

    var flag: MessageFlags {
        switch self {
        case .seen: .seen
        case .flagged: .flagged
        case .label, .move, .delete: []
        }
    }
}
