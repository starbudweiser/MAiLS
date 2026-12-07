import Foundation
import Testing
@testable import MAiLSCore

@Suite("Outils de rédaction")
struct ComposeToolsTests {
    let text = "Le tournage commence jeudi. Le matériel arrive Jeudi matin ; jeudis libres, (jeudi) ok."

    @Test func chercherSansCasseEtMotEntier() {
        #expect(TextSearch.ranges(of: "jeudi", in: text).count == 4)
        #expect(TextSearch.ranges(of: "jeudi", in: text, options: .init(caseSensitive: true)).count == 3)
        #expect(TextSearch.ranges(of: "jeudi", in: text, options: .init(wholeWord: true)).count == 3)
        #expect(TextSearch.ranges(of: "", in: text).isEmpty)
        #expect(TextSearch.ranges(of: "a.b", in: "axb a.b").count == 1)
    }

    @Test func remplacer() {
        let one = TextSearch.ranges(of: "jeudi", in: text)[0]
        #expect(TextSearch.replacing(one, with: "vendredi", in: text).hasPrefix("Le tournage commence vendredi."))
        let all = TextSearch.replacingAll("jeudi", with: "$1 vendredi", in: text, options: .init(wholeWord: true))
        #expect(all.count == 3)
        #expect(all.text.contains("$1 vendredi matin"))
        #expect(all.text.contains("jeudis libres"))
    }

    let people = [
        ContactCandidate(name: "Julie Roux", email: "julie.roux@exemple.fr", label: "Domicile", source: .contacts),
        ContactCandidate(name: "Julie Roux", email: "j.roux@atelier-exemple.com", label: "Travail", source: .contacts),
        ContactCandidate(name: "Julien Bernard", email: "julien.bernard@exemple.org", source: .contacts),
        ContactCandidate(name: "Agence Jules", email: "contact@agence-jules.fr", source: .exchanged),
        ContactCandidate(name: "Hélène Durand", email: "h.durand@exemple.fr", organization: "Studio Lumière", source: .contacts),
        ContactCandidate(name: nil, email: "julie.roux@exemple.fr", source: .exchanged),
    ]

    @Test func suggestionsClasseesEtSansDoublon() {
        let found = ContactSuggest.suggestions(for: "jul", in: people)
        #expect(found.map(\.email) == ["j.roux@atelier-exemple.com", "julie.roux@exemple.fr", "julien.bernard@exemple.org", "contact@agence-jules.fr"])
        #expect(found.first { $0.email == "julie.roux@exemple.fr" }?.source == .contacts)
    }

    @Test func suggestionsAccentsSocieteEtExclusions() {
        #expect(ContactSuggest.suggestions(for: "hel", in: people).first?.email == "h.durand@exemple.fr")
        #expect(ContactSuggest.suggestions(for: "lumi", in: people).first?.email == "h.durand@exemple.fr")
        #expect(ContactSuggest.suggestions(for: "j", in: people).isEmpty)
        #expect(!ContactSuggest.suggestions(for: "jul", in: people, excluding: ["JULIE.ROUX@exemple.fr"]).contains { $0.email == "julie.roux@exemple.fr" })
    }

    @Test func formeDeLAdresse() {
        #expect(people[0].formatted == "Julie Roux <julie.roux@exemple.fr>")
        #expect(ContactCandidate(name: "Roux, Julie", email: "a@b.fr", source: .contacts).formatted == "\"Roux, Julie\" <a@b.fr>")
        #expect(Draft.addresses(people[0].formatted).valid.first?.email == "julie.roux@exemple.fr")
    }

    @Test func brouillonReprisGardeSesPiecesJointes() {
        let pdf = Data((0..<3000).map { UInt8($0 % 251) })
        let message = OutgoingMessage(from: MailAddress(name: nil, email: "moi@exemple.test"), to: [MailAddress(name: nil, email: "toi@exemple.test")],
                                      subject: "Devis", text: "Voici.", html: "<p>Voici.<img src=\"cid:sig1\"></p>",
                                      attachments: [OutgoingAttachment(filename: "devis été.pdf", mimeType: "application/pdf", data: pdf),
                                                    OutgoingAttachment(filename: "note.txt", mimeType: "text/plain", data: Data("bonjour".utf8)),
                                                    OutgoingAttachment(filename: "sig.png", mimeType: "image/png", data: Data([1, 2, 3]), contentID: "sig1")])
        let files = Draft.resumedAttachments(from: Array(message.data()))
        #expect(files.map(\.filename) == ["devis été.pdf", "note.txt"])
        #expect(files.first?.data == pdf)
        #expect(files.first?.mimeType == "application/pdf")
        #expect(files.last?.data == Data("bonjour".utf8))
    }
}

@Suite("Fond papier") struct PaperTintTests {
    @Test func fondsBlancsTeintes() {
        let html = ##"<body style="background:#fff"><table bgcolor="#FFFFFF"><tr><td style="background-color: white; color:#fff">a</td><td bgcolor=white>b</td></tr></table><style>.x{background:rgb(255, 255, 255)}</style></body>"##
        let out = PaperTint.apply(html, paper: "#F7F1E3")
        #expect(!out.lowercased().contains("background:#fff\""))
        #expect(out.contains(##"bgcolor="#F7F1E3""##))
        #expect(out.contains("background-color: #F7F1E3"))
        #expect(out.contains("color:#fff"))  // le texte blanc ne change pas
        #expect(out.contains("bgcolor=#F7F1E3"))
        #expect(out.contains("background:#F7F1E3"))
    }

    @Test func autresCouleursIntactes() {
        let html = ##"<div style="background:#1a1a1a"><p style="background-color:#e0e0e0">x</p><p style="background:#eaf4ff">y</p><td bgcolor="#ffcc00"></td><i style="background:#ffffff80 url(x.png)"></i><b style="background:rgba(255,255,255,0.5)"></b></div>"##
        #expect(PaperTint.apply(html, paper: "#F7F1E3") == html)
    }

    @Test func grisClairsTeintesSelonLeurClarte() {
        // Bande gris-bleu d'une lettre d'information : teintée, un peu plus foncée que le blanc.
        let out = PaperTint.apply(##"<td bgcolor="#F4F6F9"><p style="background:#ffffff">"##, paper: "#F7F1E3")
        #expect(out == ##"<td bgcolor="#ECE8DE"><p style="background:#F7F1E3">"##)
    }

    @Test func hexaAvecOpacite() {
        let out = PaperTint.apply(##"<a style="background-color:#ffff"><b style="background:#FFFFFFFF"><i style="background:#fff8"><u style="background:#ffffff80">"##, paper: "#F7F1E3")
        #expect(out == ##"<a style="background-color:#F7F1E3"><b style="background:#F7F1E3"><i style="background:#fff8"><u style="background:#ffffff80">"##)
    }

    @Test func presqueBlancTeinte() {
        #expect(PaperTint.apply(##"<td style="background:#FDFDFD">"##, paper: "#ECE3D0") == ##"<td style="background:#EAE1CE">"##)
    }
}

@Suite("Message cité") struct QuotedMessageTests {
    private let original = ##"<!doctype html><html><head><style>body{background:#fff}</style></head><body><style>p{color:red}</style><h2>Bonjour</h2><p>Voici <b>la version</b>.</p><img src="data:image/png;base64,AAAA"></body></html>"##

    @Test func corpsNettoye() {
        let quote = QuotedMessage(header: "Le 7 déc., Léa a écrit :", author: "Léa", date: "7 déc.", text: "Bonjour\n\nVoici la version.", originalHTML: original)
        #expect(quote.html == ##"<h2>Bonjour</h2><p>Voici <b>la version</b>.</p><img src="data:image/png;base64,AAAA">"##)
        #expect(quote.paragraphs == ["Bonjour", "Voici la version."])
        #expect(quote.plainQuoted == "Le 7 déc., Léa a écrit :\n> Bonjour\n> \n> Voici la version.")
    }

    @Test func imageTropLourdeRetiree() {
        let big = "<body><p>a</p><img src=\"data:image/png;base64," + String(repeating: "A", count: 120_000) + "\"></body>"
        #expect(QuotedMessage(header: "h", author: "a", date: "d", text: "a", originalHTML: big).html == "<p>a</p>")
    }

    @Test func reponseAvecCitationAPart() {
        var headers = ParsedHeaders()
        headers.subject = "Essai"
        headers.from = MailAddress(name: "Léa", email: "lea@example.com")
        let quote = QuotedMessage(header: "Le 7 déc., Léa a écrit :", author: "Léa", date: "7 déc.", text: "Bonjour", originalHTML: original)
        var draft = Draft.answering(headers, text: "Bonjour", kind: .reply, ownAddress: "moi@example.com", quoteHeader: "x", quote: quote)
        #expect(draft.body.isEmpty)
        #expect(draft.quoteHeader == nil)
        draft.body = "Merci !"
        let message = draft.message(from: MailAddress(name: nil, email: "moi@example.com"), signature: nil)
        #expect(message.text == "Merci !\n\nLe 7 déc., Léa a écrit :\n> Bonjour")
        #expect(message.html?.contains(##"<blockquote type="cite""##) == true)
        #expect(message.html?.contains("<h2>Bonjour</h2>") == true)
        #expect(message.html?.contains("Merci !") == true)
    }

    @Test func extraitsSeulsNeCitentPasToutLeMessage() {
        var draft = Draft()
        draft.body = "Oui."
        draft.quote = QuotedMessage(header: "h", author: "Léa", date: "d", text: "Bonjour", originalHTML: original, included: false)
        let message = draft.message(from: MailAddress(name: nil, email: "moi@example.com"), signature: nil)
        #expect(message.text == "Oui.")
        #expect(message.html == nil)
    }
}
