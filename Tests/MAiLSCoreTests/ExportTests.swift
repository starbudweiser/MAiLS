import Foundation
import Testing
@testable import MAiLSCore

@Suite struct ExportTests {
    private func message(_ raw: String) -> ReadableMessage { ReadableMessage.make(from: Array(raw.replacingOccurrences(of: "\n", with: "\r\n").utf8)) }
    private let labels = MessageDocument.Labels(from: "De", to: "À", cc: "Cc", attachments: "Pièces jointes", noSubject: "(sans objet)")

    @Test func plainMessagesAreCutIntoRemovableParts() {
        let html = MessageDocument.html(message("""
            Subject: Devis <script>
            From: a@b.example
            To: c@d.example

            Bonjour, voici le devis demandé pour le tournage.

            Ce message est confidentiel et réservé à son destinataire.

            -- 
            Atelier Nord

            Le 1 décembre, Camille a écrit :
            > Pouvez-vous l'envoyer ?
            """), date: "3 décembre", labels: labels)
        for kind in ["entete", "dest", "mentions", "signature", "citation"] { #expect(html.contains("data-mx=\"\(kind)\""), "\(kind)") }
        #expect(!html.contains("<script>"))
        #expect(html.contains("default-src 'none'"))
    }

    @Test func htmlQuotesAndSignaturesAreMarkedBeforeClassesAreDropped() {
        let out = HTMLSanitizer.sanitize("<div class=\"gmail_signature\">S</div><blockquote type=\"cite\">Q</blockquote><div class=\"x\">y</div>").html
        #expect(out.contains("data-mx=\"signature\""))
        #expect(out.contains("data-mx=\"citation\""))
        #expect(!out.contains("class="))
    }
}

@Suite struct MailtoTests {
    @Test func readsAddressesSubjectAndBody() throws {
        let url = try #require(URL(string: "mailto:a@b.example,c@d.example?subject=Devis%20%C3%A9t%C3%A9&cc=e@f.example&body=Un%0ADeux%00&bcc=x@y.example"))
        let link = try #require(Mailto(url))
        #expect(link.to == ["a@b.example", "c@d.example"])
        #expect(link.cc == ["e@f.example"])
        #expect(link.subject == "Devis été")
        #expect(link.body == "Un\nDeux")
        #expect(Mailto(URL(string: "https://b.example")!) == nil)
    }
}
