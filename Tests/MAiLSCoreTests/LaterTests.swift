import Foundation
import Testing
@testable import MAiLSCore

@Suite struct LaterTests {
    private func message(_ uid: UInt32, _ id: String, replyTo: String? = nil) -> StoredMessage {
        var headers = ParsedHeaders()
        headers.subject = id
        headers.messageID = id
        headers.inReplyTo = replyTo
        headers.from = MailAddress(name: "Hélène", email: "helene@exemple.fr")
        return StoredMessage(uid: uid, flags: [], internalAt: Int64(uid), size: 1, headers: headers)
    }

    @Test func reporterPuisRetour() async throws {
        let store = try MailStore(path: temporaryDatabasePath())
        let account = try await store.ensureAccount(label: "a", host: "h", port: 993, username: "u")
        let inbox = try await store.ensureFolder(accountID: account, path: "INBOX", role: "inbox")
        try await store.upsert([message(1, "a@x"), message(2, "b@x")], folderID: inbox.id)
        #expect(try await store.messageIDs(folderID: inbox.id, uids: [1]) == ["a@x"])
        try await store.snooze(["a@x"], until: Date().addingTimeInterval(3600))
        #expect(try await store.page(MessageQuery(folderID: inbox.id), offset: 0, limit: 9).map(\.uid) == [2])
        #expect(try await store.page(MessageQuery(box: .snoozed), offset: 0, limit: 9).map(\.uid) == [1])
        #expect(try await store.count(MessageQuery(box: .snoozed)) == 1)
        #expect(try await store.search(folderID: inbox.id, query: "a@x").count == 1)
        #expect(try await store.wakeSnoozed(now: Date().addingTimeInterval(7200)) == 1)
        #expect(try await store.count(MessageQuery(folderID: inbox.id)) == 2)
    }

    @Test func aRelancerTantQuAucuneReponse() async throws {
        let store = try MailStore(path: temporaryDatabasePath())
        let account = try await store.ensureAccount(label: "a", host: "h", port: 993, username: "u")
        let sent = try await store.ensureFolder(accountID: account, path: "Sent", role: "sent")
        try await store.upsert([message(1, "devis@x")], folderID: sent.id)
        try await store.followUp("devis@x", due: Date().addingTimeInterval(3600))
        #expect(try await store.laterCounts().followUp == 0)
        try await store.followUp("devis@x", due: Date().addingTimeInterval(-10))
        #expect(try await store.laterCounts().followUp == 1)
        try await store.upsert([message(2, "oui@x", replyTo: "devis@x")], folderID: sent.id)
        #expect(try await store.laterCounts().followUp == 0)
        #expect(try await store.contacts(matching: "hél").map(\.email) == ["helene@exemple.fr"])
        #expect(try await store.contacts(matching: "%").isEmpty)
    }

    @Test func recherchePalette() {
        #expect(CommandSearch.matches("Répondre à tous", query: "repondre tous"))
        #expect(!CommandSearch.matches("Archiver", query: "arch x"))
        #expect(CommandSearch.rank("Archiver", query: "ar") == 0 && CommandSearch.rank("Aller à « Archive »", query: "arch") == 1)
    }
}
