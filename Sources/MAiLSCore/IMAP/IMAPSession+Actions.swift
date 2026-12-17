import Foundation
import IMAPCommands
import NIOCore
import NIOIMAP

/// Les seules commandes qui modifient le serveur. Chacune répond à une action explicite de l'utilisateur (voir `AccountSession.perform`).
/// « Supprimer » déplace vers la Corbeille ; l'effacement définitif n'existe que là et dans les Indésirables, après confirmation.
extension IMAPSession {
    public struct Features: Sendable, Equatable {
        public var move: Bool
        public var uidPlus: Bool
    }

    public func features() async throws -> Features {
        try await connection.send(.capability) { _, responses in
            var features = Features(move: false, uidPlus: false)
            for try await response in responses {
                switch response {
                case .untagged(.capabilityData(let list)):
                    features = Features(move: list.contains(.move), uidPlus: list.contains(.uidPlus))
                case .tagged(let tagged):
                    do { _ = try tagged.getOK() } catch { throw MoteurError.commandFailed("CAPABILITY : \(tagged.state)") }
                default:
                    break
                }
            }
            return features
        }
    }

    /// Ajoute ou retire un drapeau (`UID STORE ±FLAGS.SILENT`). Le dossier doit être ouvert par `select`.
    public func setFlag(_ flag: MessageFlags, to value: Bool, uids: [UInt32]) async throws {
        let imapFlags: [Flag] = flag == .seen ? [.seen] : flag == .flagged ? [.flagged] : []
        guard !imapFlags.isEmpty, let set = Self.set(uids) else { return }
        let change: StoreFlags = value ? .add(silent: true, list: imapFlags) : .remove(silent: true, list: imapFlags)
        try await run(.uidStore(.set(set), [], .flags(change)), "UID STORE")
    }

    /// Pose une étiquette (drapeau et couleur d'Apple Mail) ou la retire. Le dossier doit être ouvert par `select`.
    public func setLabel(_ label: FlagLabel?, uids: [UInt32]) async throws {
        guard let set = Self.set(uids) else { return }
        let all: [(MessageFlags, Flag)] = [(.flagged, .flagged), (.colorBit0, .keyword(.colorBit0)),
                                          (.colorBit1, .keyword(.colorBit1)), (.colorBit2, .keyword(.colorBit2))]
        let wanted = label?.flags ?? []
        let add = all.filter { wanted.contains($0.0) }.map(\.1)
        let remove = all.filter { !wanted.contains($0.0) }.map(\.1)
        if !remove.isEmpty { try await run(.uidStore(.set(set), [], .flags(.remove(silent: true, list: remove))), "UID STORE") }
        if !add.isEmpty { try await run(.uidStore(.set(set), [], .flags(.add(silent: true, list: add))), "UID STORE") }
    }

    /// Déplace des messages du dossier ouvert vers `path` : `UID MOVE`, ou à défaut copie, marquage et `UID EXPUNGE` **de ces seuls UID**.
    /// Sans MOVE ni UIDPLUS, on refuse : un `EXPUNGE` global effacerait aussi des messages que personne n'a demandé d'effacer.
    public func move(uids: [UInt32], to path: String, features: Features) async throws {
        guard let set = Self.set(uids) else { return }
        let target = MailboxName(Array(path.utf8))
        if features.move {
            try await run(.uidMove(.set(set), target), "UID MOVE")
        } else if features.uidPlus {
            try await run(.uidCopy(.set(set), target), "UID COPY")
            try await run(.uidStore(.set(set), [], .flags(.add(silent: true, list: [.deleted]))), "UID STORE")
            try await run(.uidExpunge(.set(set)), "UID EXPUNGE")
        } else {
            throw MoteurError.unsafeMove
        }
    }

    /// Efface ces messages du dossier ouvert : marquage puis `UID EXPUNGE` **de ces seuls UID**. Sans UIDPLUS, on refuse.
    public func delete(uids: [UInt32], features: Features) async throws {
        guard let set = Self.set(uids) else { return }
        guard features.uidPlus else { throw MoteurError.unsafeMove }
        try await run(.uidStore(.set(set), [], .flags(.add(silent: true, list: [.deleted]))), "UID STORE")
        try await run(.uidExpunge(.set(set)), "UID EXPUNGE")
    }

    /// Crée un dossier sur le serveur (`CREATE`) ; `path` est le nom brut complet, parents compris.
    public func createFolder(_ path: String) async throws {
        try await run(.create(MailboxName(Array(path.utf8)), []), "CREATE")
    }

    /// Renomme un dossier du serveur (`RENAME`), sous-dossiers compris : il ne doit plus être ouvert sur cette connexion.
    public func renameFolder(from old: String, to new: String) async throws {
        try await run(.rename(from: MailboxName(Array(old.utf8)), to: MailboxName(Array(new.utf8)), parameters: [:]), "RENAME")
    }

    /// Supprime un dossier du serveur (`DELETE`) : il doit être vide de sous-dossiers, et ne plus être ouvert sur cette connexion.
    public func deleteFolder(_ path: String) async throws {
        try await run(.delete(MailboxName(Array(path.utf8))), "DELETE")
    }

    /// Dépose un message déjà lu dans `path` (la copie d'un envoi dans « Envoyés », ou un brouillon avec `draft`).
    public func append(_ data: Data, to path: String, draft: Bool = false) async throws {
        let flags: [Flag] = draft ? [.seen, .draft] : [.seen]
        let message = AppendMessage(options: AppendOptions(flagList: flags), data: AppendData(byteCount: data.count))
        let tagged = try await connection.append(to: MailboxName(Array(path.utf8))) { _, responses, writer in
            try await writer.write(message: message) { try await $0.write(messageBytes: ByteBuffer(bytes: data)) }
            try await writer.finish()
            return try await responses.waitForCompletion()
        }
        do { _ = try tagged.getOK() } catch { throw MoteurError.commandFailed("APPEND : \(tagged.state)") }
    }

    /// UID des messages du dossier ouvert qui portent ce Message-ID (un brouillon et ses versions).
    public func uids(withMessageID id: String) async throws -> [UInt32] {
        let bare = id.trimmingCharacters(in: CharacterSet(charactersIn: "<> "))
        guard !bare.isEmpty else { return [] }
        return try await connection.send(.uidSearch(key: .header("Message-ID", ByteBuffer(string: bare)))) { _, responses in
            var found: [UInt32] = []
            for try await response in responses {
                switch response {
                case .untagged(.mailboxData(.search(let ids, _))): found += ids.map(\.rawValue)
                case .tagged(let tagged):
                    do { _ = try tagged.getOK() } catch { throw MoteurError.commandFailed("UID SEARCH : \(tagged.state)") }
                default: break
                }
            }
            return found
        }
    }

    private func run(_ command: Command, _ name: String) async throws {
        let tagged = try await connection.send(command) { _, responses in try await responses.waitForCompletion() }
        do { _ = try tagged.getOK() } catch { throw MoteurError.commandFailed("\(name) : \(tagged.state)") }
    }

    private static func set(_ uids: [UInt32]) -> MessageIdentifierSetNonEmpty<UID>? {
        var set = MessageIdentifierSet<UID>()
        for uid in uids where uid > 0 { set.formUnion(MessageIdentifierSet(UID(rawValue: uid))) }
        return MessageIdentifierSetNonEmpty(set: set)
    }
}
