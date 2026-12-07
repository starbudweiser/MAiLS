import Foundation
import Testing

@testable import MAiLSCore

/// Essais contre un vrai Dovecot (Fixtures/dovecot/start_dovecot.sh start). Ignorés si MOTEUR_DOVECOT_PORT n'est pas défini :
///   MOTEUR_DOVECOT_PORT=14500 swift test --filter Dovecot
private let dovecotPort: UInt16? = ProcessInfo.processInfo.environment["MOTEUR_DOVECOT_PORT"].flatMap { UInt16($0) }

@Suite("Dovecot réel", .serialized, .enabled(if: dovecotPort != nil))
struct DovecotTests {
    let endpoint = ServerEndpoint(host: "127.0.0.1", port: dovecotPort ?? 0, useTLS: false)

    @Test func copieDUnEnvoiDeposeeDansEnvoyes() async throws {
        let message = OutgoingMessage(from: MailAddress(name: nil, email: "moi@exemple.fr"),
                                      to: [MailAddress(name: nil, email: "zoe@exemple.fr")], subject: "Copie d'essai", text: "Bonjour é")
        try await IMAPSession.withSession(endpoint: endpoint) { session in
            try await session.login(username: "test", password: "test")
            let before = try await session.examine("Sent").exists
            try await session.append(message.data(), to: "Sent")
            #expect(try await session.examine("Sent").exists == before + 1)
        }
    }

    @Test func brouillonRangeRemplacePuisEfface() async throws {
        var account = AccountConfig(label: "Dev", host: "127.0.0.1", port: dovecotPort ?? 0, useTLS: false, username: "test")
        account.email = "moi@exemple.fr"
        func draft(_ text: String) -> OutgoingMessage {
            OutgoingMessage(from: MailAddress(name: nil, email: "moi@exemple.fr"), to: [MailAddress(name: nil, email: "zoe@exemple.fr")],
                            subject: "Brouillon d'essai", text: text)
        }
        func count(_ id: String) async throws -> Int {
            try await IMAPSession.withSession(endpoint: endpoint) { session in
                try await session.login(username: "test", password: "test")
                _ = try await session.select("Drafts")
                return try await session.uids(withMessageID: id).count
            }
        }
        let first = draft("Première version"), second = draft("Seconde version")
        try await DraftUploader.save(first, account: account, password: "test", path: "Drafts", replacing: nil)
        #expect(try await count(first.messageID) == 1)
        try await DraftUploader.save(second, account: account, password: "test", path: "Drafts", replacing: first.messageID)
        #expect(try await count(first.messageID) == 0)
        #expect(try await count(second.messageID) == 1)
        try await DraftUploader.remove(second.messageID, account: account, password: "test", path: "Drafts")
        #expect(try await count(second.messageID) == 0)
    }

    @Test func apercuLuParSectionSansToutTelecharger() async throws {
        let id = "apercu-\(UUID().uuidString)@exemple.fr"
        let plain = Data("Réunion décalée à 15 h, la salle n'est libre qu'après.\r\n\r\n> ancien message\r\n".utf8).base64EncodedString()
        let raw = """
            From: Anna <anna@exemple.fr>\r
            To: moi@exemple.fr\r
            Subject: Réunion\r
            Message-ID: <\(id)>\r
            MIME-Version: 1.0\r
            Content-Type: multipart/mixed; boundary="ext"\r
            \r
            --ext\r
            Content-Type: multipart/alternative; boundary="alt"\r
            \r
            --alt\r
            Content-Type: text/plain; charset=utf-8\r
            Content-Transfer-Encoding: base64\r
            \r
            \(plain)\r
            --alt\r
            Content-Type: text/html; charset=utf-8\r
            \r
            <p>Version HTML</p>\r
            --alt--\r
            --ext\r
            Content-Type: application/pdf; name="devis.pdf"\r
            Content-Disposition: attachment; filename="devis.pdf"\r
            Content-Transfer-Encoding: base64\r
            \r
            JVBERi0xLjQK\r
            --ext--\r

            """
        try await IMAPSession.withSession(endpoint: endpoint) { session in
            try await session.login(username: "test", password: "test")
            try await session.append(Data(raw.utf8), to: "Sent")
            _ = try await session.examine("Sent")
            let uid = try #require(try await session.uids(withMessageID: id).first)
            let found = try await session.fetchAttachmentList(uids: uid...uid)
            #expect(found.attachments[uid]?.map(\.name) == ["devis.pdf"])
            let part = try #require(found.texts[uid])
            #expect(part.section == [1, 1])
            #expect(!part.html)
            let bytes = try await session.fetchPartStart(uids: [uid], section: part.section, bytes: 40)
            #expect(bytes[uid]?.count == 40)  // seulement le début
            let preview = try #require(MessagePreview.make(from: bytes[uid] ?? [], part: part))
            #expect(preview.hasPrefix("Réunion décalée"))
        }
    }

    @Test func rolesDesDossiersViaSpecialUse() async throws {
        let folders = try await IMAPSession.withSession(endpoint: endpoint) { session in
            try await session.login(username: "test", password: "test")
            return try await session.listFolders()
        }
        let roles = Dictionary(uniqueKeysWithValues: folders.map { ($0.path, $0.role) })
        #expect(roles["Sent"] == "sent")
        #expect(roles["Trash"] == "trash")
        #expect(roles["Drafts"] == "drafts")
        #expect(roles["Archive"] == "archive")
        #expect(roles["INBOX"] == .some(nil))
    }

    @Test func synchroDuDossierArchiveEtLectureSansEffetDeBord() async throws {
        let maildir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(".dovecot/Maildir/.Archive/cur")
        let before = try FileManager.default.contentsOfDirectory(atPath: maildir.path).sorted()

        let store = try MailStore(path: temporaryDatabasePath())
        let account = try await store.ensureAccount(label: "d", host: "127.0.0.1", port: Int(endpoint.port), username: "test")
        let report = try await IMAPSession.withSession(endpoint: endpoint) { session in
            try await session.login(username: "test", password: "test")
            let r = try await SyncEngine(store: store, batchSize: 500).syncFolder(session: session, accountID: account, path: "Archive")
            // Lire le corps de messages non lus ne doit rien changer côté serveur.
            for uid: UInt32 in [2450, 2460, 2499] {
                let bytes = try await session.fetchMessage(uid: uid)
                #expect(String(decoding: bytes, as: UTF8.self).contains("Message-ID"))
            }
            return r
        }
        #expect(report.newMessages == 2500)
        let folder = try await store.ensureFolder(accountID: account, path: "Archive", role: nil)
        let page = try await store.latest(folderID: folder.id, limit: 2500)
        #expect(page.count == 2500)
        #expect(page.allSatisfy { !$0.subject.isEmpty && !$0.subject.contains("=?") })
        #expect(page.allSatisfy { $0.fromEmail?.contains("@") == true })
        #expect(try await store.search(folderID: folder.id, query: "securite").count > 0)

        let after = try FileManager.default.contentsOfDirectory(atPath: maildir.path).sorted()
        #expect(before == after, "la lecture a modifié la boîte (drapeaux ou fichiers)")
    }

    /// Les commandes d'écriture sur un vrai serveur : drapeau, déplacement par MOVE et par le repli, retour à l'état de départ.
    @Test(arguments: [true, false]) func actionsSurUnVraiServeur(useMove: Bool) async throws {
        try await IMAPSession.withSession(endpoint: endpoint) { session in
            try await session.login(username: "test", password: "test")
            var features = try await session.features()
            #expect(features.move && features.uidPlus)
            if !useMove { features.move = false }
            let source = try await session.select("Sent")
            let uid = try #require(try await session.fetchAllFlags().keys.max())
            try await session.setFlag(.flagged, to: true, uids: [uid])
            #expect(try await session.fetchAllFlags()[uid]?.contains(.flagged) == true)
            try await session.setFlag(.flagged, to: false, uids: [uid])
            #expect(try await session.fetchAllFlags()[uid]?.contains(.flagged) == false)

            let junkBefore = try await session.status("Trash").messages
            try await session.move(uids: [uid], to: "Trash", features: features)
            #expect(try await session.fetchAllFlags()[uid] == nil)
            #expect(try await session.status("Trash").messages == junkBefore + 1)
            let moved = try await session.select("Trash")
            try await session.move(uids: [moved.uidNext - 1], to: "Sent", features: features)
            #expect(try await session.status("Trash").messages == junkBefore)
            #expect(try await session.status("Sent").messages == source.exists)
        }
    }

    @Test func effacementDefinitifDansLaCorbeille() async throws {
        try await IMAPSession.withSession(endpoint: endpoint) { session in
            try await session.login(username: "test", password: "test")
            let features = try await session.features()
            let message = OutgoingMessage(from: MailAddress(name: nil, email: "moi@exemple.fr"),
                                          to: [MailAddress(name: nil, email: "zoe@exemple.fr")], subject: "À effacer", text: "x")
            let before = try await session.select("Trash")
            try await session.append(message.data(), to: "Trash")
            let after = try await session.select("Trash")
            try await session.delete(uids: [after.uidNext - 1], features: features)
            // Seul ce message part : les autres de la Corbeille restent.
            #expect(try await session.select("Trash").exists == before.exists)
        }
    }

    @Test func idleSeReveille() async throws {
        // Livre un message dans Trash (non utilisé ailleurs) et attend la notification IDLE.
        let maildir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(".dovecot/Maildir/.Trash/new")
        let name = "17999\(Int.random(in: 10000...99999)).M\(UInt32.random(in: 1...999999))P1.test"
        let deliver = Task.detached {
            try await Task.sleep(for: .seconds(1))
            try Data("From: a@b.fr\r\nSubject: idle\r\nMessage-ID: <idle@x>\r\n\r\ncorps\r\n".utf8)
                .write(to: maildir.appendingPathComponent(name))
        }
        let clock = ContinuousClock()
        let elapsed: Duration = try await IMAPSession.withSession(endpoint: endpoint) { session in
            try await session.login(username: "test", password: "test")
            _ = try await session.examine("Trash")
            let t0 = clock.now
            _ = try await session.idleUntilNewMessage()
            return clock.now - t0
        }
        try await deliver.value
        try? FileManager.default.removeItem(at: maildir.appendingPathComponent(name))  // ne laisse pas de trace (déjà indexé : nettoyage best effort)
        #expect(elapsed < .seconds(10), "IDLE n'a réagi qu'après \(elapsed)")
    }

    @Test func idleBorneEnTempsSurDovecot() async throws {
        try await IMAPSession.withSession(endpoint: endpoint) { session in
            try await session.login(username: "test", password: "test")
            _ = try await session.examine("Drafts")
            #expect(try await session.idle(timeout: .milliseconds(500)) == .timedOut)
            #expect(try await session.idle(timeout: .milliseconds(500)) == .timedOut)
            #expect(try await session.fetchHeaders(uids: 1...3).count == 3)
        }
    }
}
