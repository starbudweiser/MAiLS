import Foundation
import Testing

@testable import MAiLSCore

@Suite("Actions : base locale")
struct ActionStoreTests {
    private struct Rig {
        let store: MailStore
        let account: Int64
        let inbox: Int64
    }

    private func makeRig() async throws -> Rig {
        let store = try MailStore(path: temporaryDatabasePath())
        let account = try await store.ensureAccount(label: "a", host: "h", port: 993, username: "u")
        let inbox = try await store.ensureFolder(accountID: account, path: "INBOX", role: "inbox").id
        _ = try await store.ensureFolder(accountID: account, path: "Archive", role: "archive")
        try await store.upsert((1...3).map { message(UInt32($0)) }, folderID: inbox)
        try await store.setFolderState(folderID: inbox, uidValidity: 7, uidNext: 4, syncFloor: 1, now: 0)
        return Rig(store: store, account: account, inbox: inbox)
    }

    private func message(_ uid: UInt32, flags: MessageFlags = []) -> StoredMessage {
        StoredMessage(uid: uid, flags: flags, internalAt: Int64(uid), size: 1, headers: HeaderParser.parse(Array("Subject: m\(uid)\r\n\r\n".utf8)))
    }

    @Test func deplacementMasqueToutDeSuiteEtSAnnule() async throws {
        let rig = try await makeRig()
        let ids = try await rig.store.enqueue(.move(to: "Archive"), accountID: rig.account, folderID: rig.inbox, uids: [2], notBefore: Date().addingTimeInterval(60))
        #expect(ids.count == 1)
        #expect(try await rig.store.latest(folderID: rig.inbox, limit: 10).map(\.uid) == [3, 1])
        #expect(try await rig.store.search(folderID: rig.inbox, query: "m2").isEmpty)
        #expect(try await rig.store.folderSummaries(accountID: rig.account).first { $0.id == rig.inbox }?.messageCount == 2)
        #expect(try await rig.store.claimDueOps(accountID: rig.account).isEmpty)  // pas encore à échéance
        #expect(try await rig.store.cancelOps(ids) == 1)
        #expect(try await rig.store.latest(folderID: rig.inbox, limit: 10).map(\.uid) == [3, 2, 1])
    }

    @Test func unePriseEnChargeNeSAnnulePlusEtUnRefusDefait() async throws {
        let rig = try await makeRig()
        let ids = try await rig.store.enqueue(.move(to: "Archive"), accountID: rig.account, folderID: rig.inbox, uids: [1, 2])
        let ops = try await rig.store.claimDueOps(accountID: rig.account)
        #expect(ops.map(\.uid) == [1, 2] && ops.allSatisfy { $0.folderPath == "INBOX" && $0.uidValidity == 7 && $0.action == .move(to: "Archive") })
        #expect(try await rig.store.cancelOps(ids) == 0)
        try await rig.store.failOps(ids)
        #expect(try await rig.store.messageCount(folderID: rig.inbox) == 3)
        #expect(try await rig.store.pendingOpCount(accountID: rig.account) == 0)
    }

    @Test func confirmationRetireLeMessageDeplace() async throws {
        let rig = try await makeRig()
        try await rig.store.enqueue(.move(to: "Archive"), accountID: rig.account, folderID: rig.inbox, uids: [3])
        try await rig.store.completeOps(try await rig.store.claimDueOps(accountID: rig.account))
        #expect(try await rig.store.localUIDs(folderID: rig.inbox) == [1, 2])
    }

    @Test func effacementDefinitifSeulementDepuisLaCorbeilleEtLesIndesirables() async throws {
        let rig = try await makeRig()
        // Dans la Réception, l'ordre est ignoré.
        #expect(try await rig.store.enqueue(.delete, accountID: rig.account, folderID: rig.inbox, uids: [1]).isEmpty)
        let trash = try await rig.store.ensureFolder(accountID: rig.account, path: "Trash", role: "trash").id
        try await rig.store.upsert((1...3).map { message(UInt32($0)) }, folderID: trash)
        try await rig.store.setFolderState(folderID: trash, uidValidity: 9, uidNext: 4, syncFloor: 1, now: 0)
        let ids = try await rig.store.enqueue(.delete, accountID: rig.account, folderID: trash, uids: [1, 2])
        #expect(ids.count == 2)
        #expect(try await rig.store.messageCount(folderID: trash) == 1)
        let ops = try await rig.store.claimDueOps(accountID: rig.account)
        #expect(ops.map(\.action) == [.delete, .delete])
        // Refusé par le serveur : les messages reviennent.
        try await rig.store.failOps(ids)
        #expect(try await rig.store.messageCount(folderID: trash) == 3)
        try await rig.store.enqueue(.delete, accountID: rig.account, folderID: trash, uids: [3])
        try await rig.store.completeOps(try await rig.store.claimDueOps(accountID: rig.account))
        #expect(try await rig.store.localUIDs(folderID: trash) == [1, 2])
        #expect(try await rig.store.messageCount(folderID: rig.inbox) == 3)
    }

    @Test func drapeauxGardesMalgreUneSynchroPuisAnnules() async throws {
        let rig = try await makeRig()
        let ids = try await rig.store.enqueue(.seen(true), accountID: rig.account, folderID: rig.inbox, uids: [1, 2])
        #expect(try await rig.store.unreadCount(folderID: rig.inbox) == 1)
        // La synchro annonce encore l'ancien état : l'action en attente reste affichée.
        _ = try await rig.store.reconcile(folderID: rig.inbox, serverFlags: [1: [], 2: [], 3: []])
        try await rig.store.upsert([message(1)], folderID: rig.inbox)
        #expect(try await rig.store.unreadCount(folderID: rig.inbox) == 1)
        #expect(try await rig.store.cancelOps(ids) == 2)
        #expect(try await rig.store.unreadCount(folderID: rig.inbox) == 3)
    }

    @Test func demandesSansEffetOuContraires() async throws {
        let rig = try await makeRig()
        #expect(try await rig.store.enqueue(.seen(false), accountID: rig.account, folderID: rig.inbox, uids: [1]).isEmpty)
        try await rig.store.enqueue(.flagged(true), accountID: rig.account, folderID: rig.inbox, uids: [1])
        #expect(try await rig.store.enqueue(.flagged(false), accountID: rig.account, folderID: rig.inbox, uids: [1]).isEmpty)
        #expect(try await rig.store.pendingOpCount(accountID: rig.account) == 0)
        #expect(try await rig.store.enqueue(.move(to: "INBOX"), accountID: rig.account, folderID: rig.inbox, uids: [1]).isEmpty)
        #expect(try await rig.store.enqueue(.move(to: "Ailleurs"), accountID: rig.account, folderID: rig.inbox, uids: [1]).isEmpty)
        #expect(try await rig.store.messageCount(folderID: rig.inbox) == 3)
    }

    @Test func changementDUIDVALIDITYAbandonneLesActions() async throws {
        let rig = try await makeRig()
        try await rig.store.enqueue(.seen(true), accountID: rig.account, folderID: rig.inbox, uids: [1])
        try await rig.store.wipeFolderMessages(folderID: rig.inbox)
        #expect(try await rig.store.pendingOpCount(accountID: rig.account) == 0)
    }
}

/// Les actions de bout en bout contre le serveur local.
@Suite("Actions : serveur", .serialized)
struct ActionSessionTests {
    private struct Rig {
        let server: TestServer
        let store: MailStore
        let session: AccountSession
        let account: Int64
    }

    private func makeRig(noMove: Bool = false) async throws -> Rig {
        let server = try TestServer(messages: 60, noMove: noMove)
        let store = try MailStore(path: temporaryDatabasePath())
        let config = try await store.saveAccount(AccountConfig(label: "essai", host: "127.0.0.1", port: server.port, useTLS: false, username: "test"))
        let secrets = MemorySecretStore()
        try secrets.setPassword("test", for: config.secretKey)
        let session = AccountSession(config: config, accountID: config.id!, store: store, secrets: secrets, bodyCache: try BodyCache(path: temporaryDatabasePath()))
        await session.start()
        let rig = Rig(server: server, store: store, session: session, account: config.id!)
        #expect(try await wait {
            guard case .online = await session.state else { return false }
            return try await store.folderSummaries(accountID: config.id!).first { $0.role == "trash" }?.messageCount == 40
        })
        return rig
    }

    private func wait(_ seconds: Double = 20, _ condition: () async throws -> Bool) async throws -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if try await condition() { return true }
            try await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    private func folder(_ rig: Rig, _ role: String) async throws -> FolderSummary {
        try #require(try await rig.store.folderSummaries(accountID: rig.account).first { $0.role == role })
    }

    private func sent(_ rig: Rig, _ word: String) -> Bool { rig.server.commandLog().contains { $0.contains(word) } }

    @Test func marquerCommeLuPartAuServeur() async throws {
        let rig = try await makeRig()
        defer { Task { await rig.session.stop() } }
        let inbox = try await folder(rig, "inbox")
        let unread = inbox.unreadCount
        let target = try #require(try await rig.store.latest(folderID: inbox.id, limit: 60).first { !$0.flags.contains(.seen) })
        try await rig.session.perform(.seen(true), folderID: inbox.id, uids: [target.uid])
        #expect(try await wait { try await rig.store.pendingOpCount(accountID: rig.account) == 0 })
        #expect(sent(rig, "STORE"))
        // Une resynchro complète confirme que le serveur a bien changé.
        await rig.session.refresh()
        try await Task.sleep(for: .seconds(1))
        #expect(try await folder(rig, "inbox").unreadCount == unread - 1)
    }

    @Test(arguments: [false, true]) func archiverDeplaceSurLeServeur(noMove: Bool) async throws {
        let rig = try await makeRig(noMove: noMove)
        defer { Task { await rig.session.stop() } }
        let inbox = try await folder(rig, "inbox")
        let archive = try await folder(rig, "archive")
        try await rig.session.perform(.move(to: archive.path), folderID: inbox.id, uids: [60, 59])
        #expect(try await wait {
            let pending = try await rig.store.pendingOpCount(accountID: rig.account)
            let a = try await folder(rig, "archive").messageCount
            return pending == 0 && a == archive.messageCount + 2
        })
        #expect(try await folder(rig, "inbox").messageCount == 58)
        #expect(sent(rig, "UID MOVE") == !noMove)
        #expect(sent(rig, "UID EXPUNGE") == noMove)
        await rig.session.refresh()
        try await Task.sleep(for: .seconds(1))
        #expect(try await folder(rig, "inbox").messageCount == 58)
    }

    @Test func annulerAvantLEcheanceNEnvoieRien() async throws {
        let rig = try await makeRig()
        defer { Task { await rig.session.stop() } }
        let inbox = try await folder(rig, "inbox")
        let trash = try await folder(rig, "trash")
        let ids = try await rig.session.perform(.move(to: trash.path), folderID: inbox.id, uids: [60], delay: .seconds(30))
        #expect(try await folder(rig, "inbox").messageCount == 59)
        #expect(try await rig.session.undo(ids) == 1)
        #expect(try await folder(rig, "inbox").messageCount == 60)
        #expect(!sent(rig, "MOVE") && !sent(rig, "SELECT"))
    }

    @Test func actionDiffereePartApresLeDelai() async throws {
        let rig = try await makeRig()
        defer { Task { await rig.session.stop() } }
        let inbox = try await folder(rig, "inbox")
        let trash = try await folder(rig, "trash")
        try await rig.session.perform(.move(to: trash.path), folderID: inbox.id, uids: [60], delay: .seconds(1))
        #expect(!sent(rig, "MOVE"))
        #expect(try await wait { sent(rig, "MOVE") })
    }

    @Test func refusDuServeurDefaitEtPrevient() async throws {
        let rig = try await makeRig()
        defer { Task { await rig.session.stop() } }
        let inbox = try await folder(rig, "inbox")
        // Dossier connu ici mais inconnu du serveur : le déplacement est refusé.
        _ = try await rig.store.ensureFolder(accountID: rig.account, path: "Fantome", role: nil)
        let failures = await rig.session.actionFailures()
        try await rig.session.perform(.move(to: "Fantome"), folderID: inbox.id, uids: [60])
        var iterator = failures.makeAsyncIterator()
        let message = await iterator.next()
        #expect(message?.contains("MOVE") == true)
        #expect(try await folder(rig, "inbox").messageCount == 60)
        #expect(try await rig.store.pendingOpCount(accountID: rig.account) == 0)
    }
}
