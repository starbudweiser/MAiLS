import Foundation
import Testing

@testable import MAiLSCore

@Suite("Aperçu du texte dans la liste")
struct PreviewTests {
    private func part(_ encoding: String, html: Bool = false, charset: String? = "utf-8") -> TextPartRef {
        TextPartRef(section: [1], html: html, encoding: encoding, charset: charset)
    }

    @Test func texteSimpleSurUneLigne() {
        let raw = Array("Bonjour Claire,\r\n\r\nvoici le devis   avec la remise.\r\n".utf8)
        #expect(MessagePreview.make(from: raw, part: part("7bit")) == "Bonjour Claire, voici le devis avec la remise.")
    }

    @Test func citationsEtSignatureRetirees() {
        let text = "D'accord pour le 12.\n> Le 7 déc., Chloé a écrit :\n> voici le devis\n-- \nStéphan\n06 00 00 00 00"
        #expect(MessagePreview.clean(text) == "D'accord pour le 12.")
    }

    @Test func base64CoupeAuMilieu() {
        let encoded = Data("Réunion décalée à 15 h, la salle n'est libre qu'après.".utf8).base64EncodedString()
        let cut = Array(encoded.utf8.prefix(encoded.utf8.count - 3))  // quadruplet incomplet à la fin
        let preview = MessagePreview.make(from: cut, part: part("BASE64")) ?? ""
        #expect(preview.hasPrefix("Réunion décalée à 15 h"))
        #expect(!preview.contains("Ã"))  // pas de bascule en Latin-1
    }

    @Test func utf8CoupeDansUnCaractere() {
        var bytes = Array("Café crè".utf8)
        bytes.removeLast()  // « è » coupé en deux
        let preview = MessagePreview.make(from: bytes, part: part("8bit")) ?? ""
        #expect(preview == "Café cr")
    }

    @Test func quotedPrintable() {
        let raw = Array("Bonjour =C3=A0 tous,=\r\n la suite.".utf8)
        #expect(MessagePreview.make(from: raw, part: part("quoted-printable")) == "Bonjour à tous, la suite.")
    }

    @Test func htmlSansStylesNiPreentete() {
        let html = "<html><head><style>p{color:red}</style></head><body><div style=\"display:none\">caché</div><p>Les nouveautés</p><p>de la semaine</p></body></html>"
        #expect(MessagePreview.make(from: Array(html.utf8), part: part("7bit", html: true)) == "Les nouveautés de la semaine")
    }

    @Test func bornéEtVideRendNil() {
        let long = String(repeating: "mot ", count: 200)
        let preview = MessagePreview.clean(long) ?? ""
        #expect(preview.count <= MessagePreview.maxLength)
        #expect(!preview.hasSuffix(" "))
        #expect(MessagePreview.clean("  \n> cité\n") == nil)
    }

    @Test func enregistreEtRelu() async throws {
        let store = try MailStore(path: temporaryDatabasePath())
        let account = try await store.ensureAccount(label: "a", host: "h", port: 993, username: "u")
        let inbox = try await store.ensureFolder(accountID: account, path: "INBOX", role: "inbox").id
        let messages = (1...2).map { uid in
            StoredMessage(uid: UInt32(uid), flags: [], internalAt: Int64(uid), size: 1,
                          headers: HeaderParser.parse(Array("Subject: m\(uid)\r\nMessage-ID: <m\(uid)@x>\r\n\r\n".utf8)))
        }
        try await store.upsert(messages, folderID: inbox)
        #expect(try await store.uidsToScan(folderID: inbox).sorted() == [1, 2])
        try await store.saveAttachments([:], previews: [2: "Voici le devis"], scanned: [1, 2], folderID: inbox)
        try await store.savePreviewIfMissing(folderID: inbox, uid: 1, preview: "Tiré du message ouvert")
        try await store.savePreviewIfMissing(folderID: inbox, uid: 2, preview: "ne remplace pas")
        let rows = try await store.page(MessageQuery(folderID: inbox), offset: 0, limit: 10)
        #expect(Dictionary(uniqueKeysWithValues: rows.map { ($0.uid, $0.preview) }) == [1: "Tiré du message ouvert", 2: "Voici le devis"])
        #expect(try await store.uidsToScan(folderID: inbox).isEmpty)
    }
}
