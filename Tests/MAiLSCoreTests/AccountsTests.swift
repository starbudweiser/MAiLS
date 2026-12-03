import Foundation
import Testing
@testable import MAiLSCore

@Suite struct AccountsTests {
    @Test func prereglagesChiffresEtComptesGardes() async throws {
        for preset in ProviderPreset.all {
            #expect(preset.smtp?.security != SMTPEndpoint.Security.none)
        }
        let free = try #require(ProviderPreset.all.first { $0.id == "free" }).account(address: "jean.dupont@free.fr", label: "")
        #expect(free.username == "jean.dupont")
        #expect(free.emailAddress == "jean.dupont@free.fr")

        let store = try MailStore(path: temporaryDatabasePath())
        let saved = try await store.saveAccount(free)
        #expect(try await store.accounts() == [saved])
        // Un compte enregistré avant cette version n'a ni adresse ni serveur d'envoi : ils se déduisent.
        _ = try await store.ensureAccount(label: "iCloud", host: "imap.mail.me.com", port: 993, username: "moi")
        let old = try #require(try await store.accounts().last)
        #expect(old.smtp == nil && old.emailAddress == "moi@icloud.com")
        #expect(SMTPEndpoint.matching(imapHost: old.host)?.port == 587)
    }

    @Test func receptionCommune() async throws {
        let store = try MailStore(path: temporaryDatabasePath())
        var ids: [Int64] = []
        for (index, user) in ["a", "b"].enumerated() {
            let account = try await store.ensureAccount(label: user, host: "h\(index)", port: 993, username: user)
            let folder = try await store.ensureFolder(accountID: account, path: "INBOX", role: "inbox")
            var headers = ParsedHeaders()
            headers.subject = "de \(user)"
            try await store.upsert([StoredMessage(uid: 1, flags: [], internalAt: Int64(index), size: 1, headers: headers)], folderID: folder.id)
            ids.append(folder.id)
        }
        let page = try await store.page(MessageQuery(folderIDs: ids), offset: 0, limit: 10)
        #expect(page.map(\.subject) == ["de b", "de a"])
        #expect(page.map(\.folderID) == [ids[1], ids[0]])
        #expect(try await store.count(MessageQuery(folderIDs: [])) == 0)
    }
}
