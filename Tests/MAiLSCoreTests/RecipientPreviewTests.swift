import Foundation
import Testing
@testable import MAiLSCore

@Suite struct RecipientPreviewTests {
    private let labels = RecipientPreview.Labels(from: "De", to: "À", subject: "Objet", attachments: "Pièces jointes")

    private func message(html: String? = "<html><body><p>Salut</p><img src=\"cid:sig1\"></body></html>",
                         attachments: [OutgoingAttachment] = []) -> OutgoingMessage {
        OutgoingMessage(from: MailAddress(name: "Stéphan", email: "s@exemple.fr"), to: [MailAddress(name: nil, email: "y@exemple.fr")],
                        subject: "Le Seau", text: "Salut", html: html, attachments: attachments)
    }

    @Test func inlineImagesBecomeData() {
        let png = Data([1, 2, 3])
        let m = message(attachments: [OutgoingAttachment(filename: "signature-1.png", mimeType: "image/png", data: png, contentID: "sig1")])
        let doc = RecipientPreview.document(for: m, client: .apple, appearance: .light, labels: labels)
        #expect(doc.contains("data:image/png;base64,\(png.base64EncodedString())"))
        #expect(!doc.contains("cid:sig1"))
        #expect(!doc.contains("<body><p>"))  // l'enveloppe du message est retirée
    }

    @Test func looseImageWarnsAndMovesPerClient() {
        let file = OutgoingAttachment(filename: "affiche.png", mimeType: "image/png", data: Data(count: 10))
        let m = message(attachments: [file])
        #expect(RecipientPreview.warnings(for: m, client: .apple).contains(.imagesPlacedByClient(.apple)))
        let apple = RecipientPreview.document(for: m, client: .apple, appearance: .light, labels: labels)
        #expect(apple.contains("class=\"big\""))
        let outlook = RecipientPreview.document(for: m, client: .outlook, appearance: .light, labels: labels)
        #expect(outlook.contains("class=\"chip\"") && !outlook.contains("class=\"big\""))
        let gmail = RecipientPreview.document(for: m, client: .gmail, appearance: .dark, labels: labels)
        #expect(gmail.contains("class=\"card\"") && gmail.contains("#131314"))
    }

    @Test func plainClientShowsTextAndFiles() {
        let file = OutgoingAttachment(filename: "affiche.png", mimeType: "image/png", data: Data(count: 10))
        let m = message(attachments: [file])
        let doc = RecipientPreview.document(for: m, client: .plain, appearance: .light, labels: labels)
        #expect(doc.contains("<pre>Salut</pre>") && doc.contains("affiche.png"))
        #expect(RecipientPreview.warnings(for: m, client: .plain).contains(.textOnlyClient))
    }

    @Test func heavyAndPlainOnlyWarnings() {
        let big = OutgoingAttachment(filename: "film.mov", mimeType: "video/quicktime", data: Data(count: 18 * 1_048_576))
        let w = RecipientPreview.warnings(for: message(html: nil, attachments: [big]), client: .gmail)
        #expect(w.contains(.plainOnly))
        #expect(w.contains { if case .heavy = $0 { true } else { false } })
        #expect(RecipientPreview.warnings(for: message(), client: .apple).isEmpty)
    }

    @Test func textIsEscaped() {
        let m = OutgoingMessage(from: MailAddress(name: "<b>x</b>", email: "s@exemple.fr"), to: [], subject: "a & b", text: "1 < 2", html: nil)
        let doc = RecipientPreview.document(for: m, client: .gmail, appearance: .light, labels: labels)
        #expect(doc.contains("&lt;b&gt;x&lt;/b&gt;") && doc.contains("a &amp; b") && doc.contains("1 &lt; 2"))
    }
}

@Suite struct InlineImageTests {
    private func draft(withImage id: String) -> (Draft, [RichParagraph]) {
        var d = Draft()
        d.to = "y@exemple.fr"
        d.body = "Salut\n\(RichImage.placeholder)\nFin"
        d.attachments = [OutgoingAttachment(filename: "affiche.png", mimeType: "image/png", data: Data([9, 9]), contentID: id)]
        let paragraphs = [RichParagraph(runs: [RichRun("Salut")]),
                          RichParagraph(align: .center, runs: [RichRun(RichImage.placeholder, image: RichImage(id: id, name: "affiche.png", width: 50))]),
                          RichParagraph(runs: [RichRun("Fin")])]
        return (d, paragraphs)
    }

    @Test func imageBecomesCidAndRidesAsRelatedPart() {
        let (d, paragraphs) = draft(withImage: "img-1@mails")
        let html = RichText.html(paragraphs)
        #expect(html.contains("cid:img-1@mails") && html.contains("width=\"300\"") && html.contains("text-align:center"))
        let message = d.message(from: MailAddress(name: nil, email: "s@exemple.fr"), signature: nil, writtenHTML: html)
        #expect(message.attachments.count == 1)
        let raw = String(decoding: message.data(), as: UTF8.self)
        #expect(raw.contains("multipart/related") && raw.contains("Content-ID: <img-1@mails>"))
        #expect(!raw.contains("Content-Disposition: attachment"))
        #expect(message.text.contains("[image]") && !message.text.contains(RichImage.placeholder))
    }

    @Test func deletedImageDoesNotTravel() {
        let (d, _) = draft(withImage: "img-2@mails")
        let html = RichText.html([RichParagraph(runs: [RichRun("Salut")])])
        let message = d.message(from: MailAddress(name: nil, email: "s@exemple.fr"), signature: nil, writtenHTML: html)
        #expect(message.attachments.isEmpty)
    }

    @Test func roundTripsThroughJSONAndStaysOutOfPlainText() throws {
        let (_, paragraphs) = draft(withImage: "img-3@mails")
        let back = try JSONDecoder().decode([RichParagraph].self, from: JSONEncoder().encode(paragraphs))
        #expect(back == paragraphs)
        #expect(RichText.plain(paragraphs).contains("[image]"))
        // Un ancien brouillon, sans le champ image, se relit.
        let old = Data(#"[{"kind":"paragraph","align":"left","indent":0,"runs":[{"text":"a","bold":false,"italic":false,"underline":false,"strike":false}]}]"#.utf8)
        #expect(try JSONDecoder().decode([RichParagraph].self, from: old).first?.runs.first?.image == nil)
    }
}
