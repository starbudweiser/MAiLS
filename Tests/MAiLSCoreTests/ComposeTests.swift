import Foundation
import Testing
@testable import MAiLSCore

@Suite struct ComposeTests {
    private let me = MailAddress(name: "Camille Moreau", email: "camille@atelier-nord.example")

    private func message(subject: String = "Devis révisé", text: String = "Bonjour,\nvoici le devis à 100 € = bon.\n.\nfin ",
                         html: String? = nil, attachments: [OutgoingAttachment] = []) -> OutgoingMessage {
        OutgoingMessage(from: me, to: [MailAddress(name: "Zoë Müller", email: "zoe@exemple.fr")],
                        bcc: [MailAddress(name: nil, email: "cache@exemple.fr")], subject: subject, text: text, html: html,
                        attachments: attachments)
    }

    @Test func allerRetourParNotreAnalyseur() {
        let raw = Array(message(html: "<p>Bonjour é</p>", attachments: [
            OutgoingAttachment(filename: "reçu.pdf", mimeType: "application/pdf", data: Data(repeating: 7, count: 500)),
            OutgoingAttachment(filename: "logo.png", mimeType: "image/png", data: Data([1, 2, 3]), contentID: "logo@mails"),
        ]).data())
        let parsed = MIMEParser.parse(raw)
        #expect(parsed.headers.subject == "Devis révisé")
        #expect(parsed.headers.to.first?.name == "Zoë Müller")
        #expect(parsed.plainText.contains("voici le devis à 100 € = bon."))
        #expect(parsed.html.contains("Bonjour é"))
        #expect(parsed.attachments.contains { $0.filename == "reçu.pdf" && $0.size == 500 })
        #expect(parsed.inlineImages["logo@mails"]?.data == [1, 2, 3])
    }

    @Test func lignesCourtesEtCopieCacheeAbsente() {
        let message = message(subject: String(repeating: "Très long objet accentué ", count: 8), text: String(repeating: "é", count: 900))
        let text = String(decoding: message.data(), as: UTF8.self)
        #expect(!text.contains("cache@exemple.fr"))
        #expect(message.recipients == ["zoe@exemple.fr", "cache@exemple.fr"])
        #expect(text.components(separatedBy: "\r\n").allSatisfy { $0.utf8.count <= 78 })
        #expect(MIMEParser.parse(Array(message.data())).headers.subject.hasPrefix("Très long objet accentué Très long"))
    }

    @Test func pasDInjectionDEnTete() {
        let text = String(decoding: message(subject: "Bonjour\r\nBcc: intrus@exemple.fr").data(), as: UTF8.self)
        #expect(!text.contains("\r\nBcc:"))
        #expect(!OutgoingMessage.isValid("a@b.fr\r\nRCPT TO:<x@y.fr>"))
        #expect(!OutgoingMessage.isValid("a b@c.fr"))
        #expect(OutgoingMessage.isValid("a.b+c@exemple.fr"))
    }

    @Test func reponseATousSansSoiMeme() {
        var headers = ParsedHeaders()
        headers.subject = "Devis"
        headers.from = MailAddress(name: "Claire", email: "claire@exemple.fr")
        headers.to = [me, MailAddress(name: "Paul, comptable", email: "paul@exemple.fr")]
        headers.messageID = "abc@exemple.fr"
        let draft = Draft.answering(headers, text: "Salut\n> avant", kind: .replyAll, ownAddress: me.email, quoteHeader: "Claire a écrit :")
        #expect(draft.subject == "Re: Devis")
        #expect(draft.to == "Claire <claire@exemple.fr>")
        #expect(Draft.addresses(draft.cc).valid.map(\.email) == ["paul@exemple.fr"])
        #expect(draft.body.hasSuffix("Claire a écrit :\n> Salut\n>> avant"))
        #expect(draft.inReplyTo == "<abc@exemple.fr>")
    }

    @Test func decoupageDesDestinataires() throws {
        #expect(Draft.segments("\"Martin, Claire\" <c@x.fr>; p@x.fr, ") == ["\"Martin, Claire\" <c@x.fr>", "p@x.fr", ""])
        #expect(Draft.segments("") == [""])
        // Un brouillon d'avant « Cci » se relit.
        let old = Data(#"{"to":"a@b.fr","cc":"","subject":"s","body":"","attachments":[],"references":[]}"#.utf8)
        #expect(try JSONDecoder().decode(Draft.self, from: old).bcc == nil)
    }

    @Test func adressesSaisies() {
        let result = Draft.addresses("claire@exemple.fr; pasuneadresse, Paul <paul@exemple.fr>")
        #expect(result.valid.map(\.email) == ["claire@exemple.fr", "paul@exemple.fr"])
        #expect(!result.invalid.isEmpty)
        #expect(Draft.addresses("  ").invalid.isEmpty)
    }
}

@Suite struct DraftTests {
    @Test func signatureAvantLeTexteRepris() {
        var draft = Draft()
        draft.to = "claire@exemple.fr"
        draft.body = "D'accord <ok>.\n\nClaire a écrit :\n> Salut"
        draft.quoteHeader = "Claire a écrit :"
        let signature = RenderedSignature(html: "<table><tr><td>Camille</td></tr></table>", text: "-- \nCamille", attachments: [])
        let message = draft.message(from: MailAddress(name: nil, email: "moi@exemple.fr"), signature: signature)
        #expect(message.text == "D'accord <ok>.\n\n-- \nCamille\n\nClaire a écrit :\n> Salut")
        #expect(message.html?.contains("D'accord &lt;ok&gt;.</div><br><table>") == true)
    }

    @Test func brouillonGardePuisSupprime() throws {
        let store = DraftStore(folder: URL(fileURLWithPath: NSTemporaryDirectory() + "drafts-\(UUID().uuidString)"))
        var draft = Draft()
        draft.subject = "Devis"
        try store.save(draft, for: "new")
        #expect(store.load("new") == draft)
        store.delete("new")
        #expect(store.load("new") == nil)
    }
}
