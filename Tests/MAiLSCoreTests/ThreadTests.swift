import Foundation
import Testing
@testable import MAiLSCore

@Suite struct ThreadTests {
    private func message(_ uid: UInt32, _ id: String, refs: [String] = [], at: Int64, read: Bool = true, subject: String = "Devis") -> StoredMessage {
        var headers = ParsedHeaders()
        headers.subject = subject
        headers.messageID = id
        headers.references = refs
        headers.inReplyTo = refs.last
        headers.sentAt = at
        return StoredMessage(uid: uid, flags: read ? .seen : [], internalAt: at, size: 1, headers: headers)
    }

    @Test func uneLigneParConversationEtLeFilEntier() async throws {
        let store = try MailStore(path: temporaryDatabasePath())
        let account = try await store.ensureAccount(label: "a", host: "h", port: 993, username: "u")
        let inbox = try await store.ensureFolder(accountID: account, path: "INBOX", role: "inbox")
        let sent = try await store.ensureFolder(accountID: account, path: "Sent", role: "sent")
        let trash = try await store.ensureFolder(accountID: account, path: "Trash", role: "trash")
        try await store.upsert([message(1, "a@x", at: 10, read: false), message(2, "c@x", refs: ["a@x", "b@x"], at: 30),
                                message(3, "z@x", at: 20)], folderID: inbox.id)
        try await store.upsert([message(1, "b@x", refs: ["a@x"], at: 25)], folderID: sent.id)
        try await store.upsert([message(1, "d@x", refs: ["a@x"], at: 40)], folderID: trash.id)

        var query = MessageQuery(folderID: inbox.id)
        query.grouped = true
        let rows = try await store.page(query, offset: 0, limit: 10)
        #expect(try await store.count(query) == 2)
        // Même objet mais sans lien : « z » reste à part.
        #expect(rows.map(\.uid) == [2, 3])
        #expect(rows[0].threadCount == 2 && !rows[0].flags.contains(.seen))
        #expect(rows[1].threadCount == 1 && rows[1].flags.contains(.seen))

        let thread = try await store.thread("a@x", accountID: account, folderID: inbox.id)
        #expect(thread.map(\.sentAt) == [10, 25, 30])
        #expect(Set(try await store.threadUIDs("a@x", folderID: inbox.id)) == [1, 2])
        query.search = SearchQuery.parse("devis")
        #expect(try await store.count(query) == 3)
    }
}
