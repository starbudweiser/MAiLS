import Foundation
import Testing
@testable import MAiLSCore

@Suite struct ModeTests {
    private let now: Int64 = 1_800_000_000
    private let day: Int64 = 86_400

    private func card(from: String = "claire@exemple.fr", subject: String = "Devis", age: Int64 = 0, flags: MessageFlags = [],
                      verdict: Verdict = .normal, bulk: Bool = false, role: String = "inbox", replyTo: String? = nil) -> ModeMessage {
        ModeMessage(folderID: 1, uid: 1, inReplyTo: replyTo, subject: subject, fromEmail: from, sentAt: now - age, flags: flags,
                    verdict: verdict, bulk: bulk, role: role)
    }

    @Test func colonnesProposees() {
        #expect(ModeRules.lane(for: card(), mine: false, now: now) == .answer)
        #expect(ModeRules.lane(for: card(bulk: true), mine: false, now: now) == .read)
        #expect(ModeRules.lane(for: card(from: "no-reply@exemple.fr"), mine: false, now: now) == .read)
        #expect(ModeRules.lane(for: card(subject: "Votre reçu"), mine: false, now: now) == .read)
        #expect(ModeRules.lane(for: card(flags: .answered), mine: false, now: now) == .done)
        #expect(ModeRules.lane(for: card(age: 8 * day, role: "archive"), mine: false, now: now) == nil)
        #expect(ModeRules.lane(for: card(verdict: .suspect), mine: false, now: now) == nil)
        #expect(ModeRules.lane(for: card(age: 3 * day, role: "sent"), mine: true, now: now) == .waiting)
        #expect(ModeRules.lane(for: card(role: "sent", replyTo: "a"), mine: true, now: now) == .done)
        #expect(ModeRules.lane(for: card(role: "sent"), mine: true, now: now) == nil)
        #expect(ModeRules.lane(for: card(age: 31 * day), mine: false, now: now) == nil)
        #expect(ModeRules.lane(for: card(bulk: true), mine: false, chosen: .answer, now: now) == .answer)
    }

    @Test func citationsRetirees() {
        #expect(ModeRules.withoutQuotes("Oui.\n\nLe 3 déc. 2026 à 10:00, Claire a écrit :\n> Bonjour") == "Oui.")
        #expect(ModeRules.withoutQuotes("Yes\nOn Thu, 3 Dec 2026, Claire <c@x.fr>\nwrote:\n> hi") == "Yes")
        #expect(ModeRules.withoutQuotes("> avant\nAprès") == "Après")
        #expect(ModeRules.withoutQuotes("> seul") == "> seul")
        #expect(ModeRules.withoutQuotes("Oui.\n\n-- \nCamille\n06 00 00 00 00") == "Oui.")
        #expect(ModeRules.withoutQuotes("Le devis est prêt.\nÀ demain") == "Le devis est prêt.\nÀ demain")
    }

    private func message(_ uid: UInt32, _ subject: String, from: String, to: String = "moi@exemple.fr", at: Int64,
                         flags: MessageFlags = [], replyTo: String? = nil) -> StoredMessage {
        var headers = ParsedHeaders()
        headers.subject = subject
        headers.messageID = "m\(uid)\(subject)@x"
        headers.inReplyTo = replyTo
        headers.from = MailAddress(name: nil, email: from)
        headers.to = [MailAddress(name: nil, email: to)]
        headers.sentAt = at
        return StoredMessage(uid: uid, flags: flags, internalAt: at, size: 1, headers: headers)
    }

    @Test func fileCorrespondantsEtTableau() async throws {
        let store = try MailStore(path: temporaryDatabasePath())
        let account = try await store.ensureAccount(label: "a", host: "h", port: 993, username: "u")
        let inbox = try await store.ensureFolder(accountID: account, path: "INBOX", role: "inbox")
        let sent = try await store.ensureFolder(accountID: account, path: "Sent", role: "sent")
        let now = Int64(Date().timeIntervalSince1970)
        try await store.upsert([
            message(1, "Devis", from: "Claire@exemple.fr", at: now - 100),
            message(2, "Lettre", from: "newsletter@exemple.fr", at: now - 50),
            message(3, "Lu", from: "paul@exemple.fr", at: now - 10, flags: .seen),
        ], folderID: inbox.id)
        try await store.upsert([
            message(1, "Autre", from: "moi@exemple.fr", to: "claire@exemple.fr", at: now - 3 * day),
            message(2, "Leurre", from: "moi@exemple.fr", to: "xclaire@exemple.fr", at: now - 4 * day),
        ], folderID: sent.id)
        let all = [inbox.id, sent.id]

        #expect(try await store.fluxQueue(inboxIDs: [inbox.id]).map(\.uid) == [2, 1])

        let people = try await store.people(folderIDs: all, own: ["moi@exemple.fr"])
        #expect(people.persons.map(\.email) == ["paul@exemple.fr", "claire@exemple.fr", "xclaire@exemple.fr"])
        #expect(people.persons[1].unread == 1)
        #expect(people.others.map(\.subject) == ["Lettre"])

        #expect(try await store.exchange(with: "claire@exemple.fr", folderIDs: all).map(\.subject) == ["Autre", "Devis"])

        var board = try await store.board(folderIDs: all, own: ["moi@exemple.fr"])
        let lanes = Dictionary(uniqueKeysWithValues: board.map { ($0.message.subject, $0.lane) })
        #expect(lanes == ["Lu": .answer, "Lettre": .read, "Devis": .answer, "Autre": .waiting, "Leurre": .waiting])

        let devis = try #require(board.first { $0.message.subject == "Devis" }?.message.messageID)
        try await store.setLane(.done, messageID: devis)
        board = try await store.board(folderIDs: all, own: ["moi@exemple.fr"])
        #expect(board.first { $0.message.subject == "Devis" }?.lane == .done)

        try await store.snooze([devis], until: Date().addingTimeInterval(3600))
        #expect(try await store.fluxQueue(inboxIDs: [inbox.id]).map(\.uid) == [2])
    }
}
