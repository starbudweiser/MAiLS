import Foundation
import Testing

@testable import MAiLSCore

@Suite("Filtrage : règles")
struct FilterRulesTests {
    private func parse(_ header: String) -> ParsedHeaders { HeaderParser.parse(Array((header + "\r\n\r\n").utf8)) }

    @Test func domaines() {
        #expect(MailDomain.registrable("a.b.exemple.co.uk") == "exemple.co.uk")
        #expect(MailDomain.registrable("www.laposte.fr") == "laposte.fr")
        #expect(MailDomain.isIPAddress("192.168.0.1") && !MailDomain.isIPAddress("exemple.fr"))
        #expect(MailDomain.isDisguised("xn--pple-43d.com") && MailDomain.imitatesBrand("paypal-securite.example"))
        #expect(!MailDomain.imitatesBrand("amelie.fr") && !MailDomain.imitatesBrand("www.amazon.fr"))
    }

    @Test func authentificationSeulsLesServeursDeConfianceComptent() {
        let h = parse("""
            Authentication-Results: dmarc.icloud.com; dmarc=fail header.from=x.example\r
            Authentication-Results: spf.icloud.com; spf=fail smtp.mailfrom=x@x.example\r
            Authentication-Results: pirate.example; dmarc=pass\r
            Authentication-Results: bimi.icloud.com; dmarc=pass
            """)
        let auth = AuthResults.parse(h.authentication, trusted: AuthResults.trustedServers(forHost: "imap.mail.me.com"))
        #expect(auth == AuthResults(spfFailed: true, dmarcFailed: true))
        #expect(AuthResults.parse(h.authentication, trusted: ["autre.fr"]) == AuthResults())
        #expect(AuthResults(stored: auth.stored) == auth)
    }

    @Test func hameconnageDansLesEnTetes() {
        let bad = PhishingScorer.headerReasons(
            fromName: "Service Colissimo La Poste", fromEmail: "info@colis-suivi.example", replyTo: nil,
            subject: "Votre colis est en attente de paiement", auth: AuthResults(dmarcFailed: true), firstContact: true)
        #expect(PhishingScorer.isSuspect(bad) && PhishingScorer.isCertain(bad))
        let friend = PhishingScorer.headerReasons(
            fromName: "Chloé Martin", fromEmail: "chloe@exemple.fr", replyTo: nil, subject: "Urgent : réunion", auth: AuthResults(),
            firstContact: true)
        #expect(!PhishingScorer.isSuspect(friend))
        let genuine = PhishingScorer.headerReasons(
            fromName: "Apple", fromEmail: "no_reply@email.apple.com", replyTo: nil, subject: "Votre reçu", auth: AuthResults(), firstContact: true)
        #expect(genuine.isEmpty)
    }

    @Test func hameconnageDansLeCorps() {
        let reasons = PhishingScorer.bodyReasons(
            links: [.init(label: "www.laposte.fr/suivi", url: "https://paiement-verif.example/x"),
                    .init(label: "ici", url: "http://203.0.113.9/login")],
            attachments: ["facture.pdf.exe"])
        #expect(Set(reasons.map(\.code)) == [.linkMismatch, .ipLink, .riskyAttachment])
        #expect(PhishingScorer.bodyReasons(
            links: [.init(label: "exemple.fr", url: "https://www.exemple.fr/a"), .init(label: "Voir", url: "https://suivi.example/c")],
            attachments: ["photo.jpg"]).isEmpty)
    }

    @Test func publiciteEtApprentissage() {
        #expect(BulkClassifier.isAd(bulk: true, subject: "-40 % ce week-end", fromEmail: "offres@lumen.example", model: nil))
        #expect(!BulkClassifier.isAd(bulk: true, subject: "Votre facture de novembre", fromEmail: "f@lumen.example", model: nil))
        #expect(!BulkClassifier.isAd(bulk: false, subject: "-40 %", fromEmail: "a@b.example", model: nil))
        var model = BulkClassifier.Model()
        model.ads = 6; model.others = 6
        model.words = ["lettre": (0, 6), "club": (0, 6)]
        #expect(!BulkClassifier.isAd(bulk: true, subject: "La lettre du club", fromEmail: nil, model: model))
    }

    @Test func motifsDeBlocage() {
        #expect(BlockedSender.normalize(" <Info@Promo.Example> ") == "info@promo.example")
        #expect(BlockedSender.normalize("promo.example") == "@promo.example")
        #expect(BlockedSender.normalize("@gmail.com") == nil && BlockedSender.normalize("n'importe quoi") == nil)
        let list = ["@promo.example": BlockedSender(pattern: "@promo.example")]
        #expect(BlockedSender.match("a@news.promo.example", in: list) != nil)
        #expect(BlockedSender.match("a@notpromo.example", in: list) == nil)
    }

    @Test func importListeDeBlocageApple() throws {
        let plist: [String: Any] = ["__kCMFBlockListStoreTopLevelKey": ["__kCMFBlockListStoreArrayKey": [
            ["__kCMFItemEmailUnformattedKey": "Spam@Exemple.fr", "__kCMFItemTypeKey": 1],
            ["__kCMFItemEmailUnformattedKey": "spam@exemple.fr", "__kCMFItemTypeKey": 1],
            ["__kCMFItemPhoneNumberUnformattedKey": "+33000000000", "__kCMFItemTypeKey": 0],
        ]]]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        let result = try AppleBlockImport.read(data)
        #expect(result.addresses == ["spam@exemple.fr"] && result.phoneNumbers == 1 && !result.fromRules)
        let other = try PropertyListSerialization.data(fromPropertyList: ["autre": 1], format: .xml, options: 0)
        #expect(throws: AppleBlockImport.Failure.unknownFormat) { try AppleBlockImport.read(other) }
        #expect(throws: AppleBlockImport.Failure.unreadable) { try AppleBlockImport.read(Data([1, 2, 3])) }
    }

    @Test func importDesReglesMail() throws {
        func rule(_ extra: [String: Any], _ criteria: [[String: String]]) -> [String: Any] {
            ["RuleName": "r", "Criteria": criteria].merging(extra) { a, _ in a }
        }
        let rules = [
            rule(["Deletes": true], [["Header": "From", "Expression": "a@x.example"]]),
            rule(["ShouldTransferMessage": true, "MailboxURL": "imap://u@h/Junk"], [["Header": "From", "Expression": "@y.example"]]),
            rule(["ShouldTransferMessage": true, "MailboxURL": "imap://u@h/Clients"], [["Header": "From", "Expression": "garde@z.example"]]),
            rule(["Deletes": true, "AllCriteriaMustBeSatisfied": true],
                 [["Header": "From", "Expression": "b@x.example"], ["Header": "Subject", "Expression": "promo"]]),
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: rules, format: .xml, options: 0)
        #expect(try AppleBlockImport.read(data).addresses == ["a@x.example", "@y.example"])
    }
}

@Suite("Filtrage : base locale")
struct FilterStoreTests {
    private struct Rig {
        let store: MailStore
        let account: Int64
        let inbox: Int64
    }

    private func message(_ uid: UInt32, from: String, subject: String, extra: String = "", at: Int64? = nil) -> StoredMessage {
        let header = "From: \(from)\r\nSubject: \(subject)\r\n\(extra)\r\n"
        return StoredMessage(uid: uid, flags: [], internalAt: at ?? Int64(uid), size: 1, headers: HeaderParser.parse(Array(header.utf8)))
    }

    private func makeRig() async throws -> Rig {
        let store = try MailStore(path: temporaryDatabasePath())
        let account = try await store.ensureAccount(label: "a", host: "imap.mail.me.com", port: 993, username: "moi@icloud.com")
        let inbox = try await store.ensureFolder(accountID: account, path: "INBOX", role: "inbox").id
        _ = try await store.ensureFolder(accountID: account, path: "Junk", role: "junk")
        _ = try await store.ensureFolder(accountID: account, path: "Trash", role: "trash")
        let sent = try await store.ensureFolder(accountID: account, path: "Sent", role: "sent").id
        try await store.upsert([StoredMessage(
            uid: 1, flags: .seen, internalAt: 1, size: 1,
            headers: HeaderParser.parse(Array("To: Ami <ami@exemple.fr>\r\nSubject: salut\r\n\r\n".utf8)))], folderID: sent)
        try await store.upsert([
            message(1, from: "Ami <ami@exemple.fr>", subject: "Photos", extra: "List-Id: <x>\r\n"),
            message(2, from: "Boutique <offres@lumen.example>", subject: "-40 %", extra: "List-Unsubscribe: <https://lumen.example/u>\r\n"),
            message(3, from: "Service Colissimo <info@colis-suivi.example>", subject: "Colis en attente de paiement",
                    extra: "Authentication-Results: dmarc.icloud.com; dmarc=fail\r\n"),
            message(4, from: "Zoé <zoe@autre.example>", subject: "Bonjour"),
        ], folderID: inbox)
        try await store.setFolderState(folderID: inbox, uidValidity: 7, uidNext: 5, syncFloor: 1, now: 0)
        return Rig(store: store, account: account, inbox: inbox)
    }

    private func verdicts(_ rig: Rig) async throws -> [UInt32: Verdict] {
        Dictionary(uniqueKeysWithValues: try await rig.store.latest(folderID: rig.inbox, limit: 20).map { ($0.uid, $0.verdict) })
    }

    @Test func parDefautSignaleSansRienDeplacer() async throws {
        let rig = try await makeRig()
        #expect(try await rig.store.runFilter(accountID: rig.account).isEmpty)
        #expect(try await verdicts(rig) == [1: .normal, 2: .ad, 3: .suspect, 4: .normal])
        let stats = try await rig.store.filterStats(accountID: rig.account)
        #expect(stats.ads == 1 && stats.suspects == 1)
        #expect(try await rig.store.page(MessageQuery(folderID: rig.inbox, filter: .ad), offset: 0, limit: 10).map(\.uid) == [2])
        let detail = try await rig.store.filterDetail(folderID: rig.inbox, uid: 3)
        #expect(detail?.reasons.contains { $0.code == .authFailed } == true && detail?.decidedByUser == false)
    }

    @Test func lAvisDeLUtilisateurPrime() async throws {
        let rig = try await makeRig()
        _ = try await rig.store.runFilter(accountID: rig.account)
        try await rig.store.judge(folderID: rig.inbox, uid: 3, as: .normal)
        try await rig.store.addBodyReasons([.init(.ipLink, ["1.2.3.4"], points: 9)], folderID: rig.inbox, uid: 3)
        #expect(try await verdicts(rig)[3] == .normal)
        #expect(try await rig.store.filterStats(accountID: rig.account).corrections == 1)
        try await rig.store.forgetLearning()
        _ = try await rig.store.runFilter(accountID: rig.account)
        #expect(try await verdicts(rig)[3] == .normal)  // l'avis reste, seul l'apprentissage est oublié
    }

    @Test func leCorpsPeutRendreSuspect() async throws {
        let rig = try await makeRig()
        _ = try await rig.store.runFilter(accountID: rig.account)
        try await rig.store.addBodyReasons(
            [.init(.linkMismatch, ["a.fr", "b.example"], points: 3), .init(.ipLink, ["1.2.3.4"], points: 3)], folderID: rig.inbox, uid: 4)
        #expect(try await verdicts(rig)[4] == .suspect)
    }

    @Test func blocageSeulementPourLaSuiteSaufDemande() async throws {
        let rig = try await makeRig()
        try await rig.store.block([BlockedSender(pattern: "@autre.example", action: .trash)], now: 10)
        #expect(try await rig.store.runFilter(accountID: rig.account).isEmpty)  // message antérieur au blocage
        try await rig.store.upsert([message(5, from: "zoe@autre.example", subject: "Encore", at: 20)], folderID: rig.inbox)
        #expect(try await rig.store.runFilter(accountID: rig.account) == [FilterMove(folderID: rig.inbox, target: "Trash", uids: [5])])
        let existing = try await rig.store.messagesFrom("@autre.example", accountID: rig.account)
        #expect(Set(existing[rig.inbox] ?? []) == [4, 5])  // rien n'a encore été mis en file
    }

    @Test func blocageVersLaCorbeilleRepriseDansLesIndesirables() async throws {
        let rig = try await makeRig()
        let junk = try await rig.store.ensureFolder(accountID: rig.account, path: "Junk", role: "junk").id
        try await rig.store.block([BlockedSender(pattern: "@bark.example", action: .trash)], now: 10)
        try await rig.store.upsert([
            message(7, from: "Bark <team@bark.example>", subject: "Devis", at: 20),
            message(8, from: "Autre <x@ailleurs.example>", subject: "Pub", at: 20),
            message(9, from: "Bark <team@bark.example>", subject: "Ancien", at: 5),
        ], folderID: junk)
        #expect(try await rig.store.runFilter(accountID: rig.account).contains(FilterMove(folderID: junk, target: "Trash", uids: [7])))
        try await rig.store.block([BlockedSender(pattern: "@lumen.example", action: .junk)], now: 10)
        try await rig.store.upsert([message(10, from: "offres@lumen.example", subject: "Promo", at: 30)], folderID: junk)
        #expect(try await rig.store.runFilter(accountID: rig.account).allSatisfy { $0.folderID != junk || $0.uids == [7] })
        // Déjà reçus : les Indésirables comptent seulement pour un blocage vers la Corbeille.
        #expect(try await rig.store.messagesFrom("@bark.example", accountID: rig.account)[junk] == nil)
        #expect(Set(try await rig.store.messagesFrom("@bark.example", accountID: rig.account, includingJunk: true)[junk] ?? []) == [7, 9])
    }

    @Test func adresseDeConfiancePasseOutreLeBlocageDuDomaine() async throws {
        let rig = try await makeRig()
        try await rig.store.block([BlockedSender(pattern: "@autre.example", action: .trash)], now: 10)
        try await rig.store.trust("zoe@autre.example")  // sortie des Indésirables à la main
        try await rig.store.upsert([message(5, from: "zoe@autre.example", subject: "Encore", at: 20),
                                    message(6, from: "max@autre.example", subject: "Lui", at: 21)], folderID: rig.inbox)
        #expect(try await rig.store.runFilter(accountID: rig.account) == [FilterMove(folderID: rig.inbox, target: "Trash", uids: [6])])
    }

    @Test func onNeSeBloquePasSoiMeme() async throws {
        let rig = try await makeRig()
        #expect(try await rig.store.block([BlockedSender(pattern: "moi@icloud.com"), BlockedSender(pattern: "x@y.example")]) == 1)
        #expect(try await rig.store.correspondents(among: ["ami@exemple.fr", "x@y.example"], since: 0) == ["ami@exemple.fr"])
    }

    @Test func rangementActiveNeToucheQueLesNouveaux() async throws {
        let rig = try await makeRig()
        var settings = FilterSettings()
        settings.adsOut = true
        settings.phishingToJunk = true
        try await rig.store.saveFilterSettings(settings, now: 100)
        #expect(try await rig.store.filterSettings() == settings)
        #expect(try await rig.store.runFilter(accountID: rig.account).isEmpty)
        try await rig.store.upsert([
            message(6, from: "offres@lumen.example", subject: "-20 %", extra: "List-Id: <l>\r\n", at: 200)
        ], folderID: rig.inbox)
        #expect(try await rig.store.runFilter(accountID: rig.account) == [FilterMove(folderID: rig.inbox, target: "Junk", uids: [6])])
    }
}
