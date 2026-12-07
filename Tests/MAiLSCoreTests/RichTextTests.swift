import Foundation
import Testing
@testable import MAiLSCore

@Suite("Texte riche")
struct RichTextTests {
    let sample = [
        RichParagraph(runs: [RichRun("Bonjour "), RichRun("Julie", bold: true), RichRun(" <ok>")]),
        RichParagraph(.title, runs: [RichRun("1. Vos fils")]),
        RichParagraph(.bullet, runs: [RichRun("marque")]),
        RichParagraph(.bullet, runs: [RichRun("nuancier", link: "exemple.fr/n")]),
        RichParagraph(.numbered, runs: [RichRun("un")]),
        RichParagraph(.numbered, runs: [RichRun("deux", color: "#3a9a4f", font: "Georgia", size: 16)]),
        RichParagraph(.quote, runs: [RichRun("cité")]),
        RichParagraph(align: .center, runs: [RichRun("centré", italic: true, underline: true, strike: true)]),
        RichParagraph(runs: []),
    ]

    @Test func htmlAuxStylesEnLigne() {
        let html = RichText.html(sample, size: 14)
        #expect(html.hasPrefix("<div style=\"font-family:-apple-system,Helvetica,Arial,sans-serif;font-size:14px"))
        #expect(html.contains("<p style=\"margin:0;\">Bonjour <b>Julie</b> &lt;ok&gt;</p>"))
        #expect(html.contains("<h2 style=\"font-size:20px;font-weight:700;margin:10px 0 4px;\">1. Vos fils</h2>"))
        #expect(html.contains("<ul style=\"margin:0 0 0 0px;padding-left:24px\"><li>marque</li><li><a href=\"https://exemple.fr/n\">nuancier</a></li></ul>"))
        #expect(html.contains("<ol style=\"margin:0 0 0 0px;padding-left:24px\"><li>un</li><li><span style=\"color:#3a9a4f;font-family:'Georgia',serif;font-size:16px;\">deux</span></li></ol>"))
        #expect(html.contains("<blockquote"))
        #expect(html.contains("text-align:center;\"><i><u><s>centré</s></u></i></p>"))
        #expect(html.contains("<br></p>"))
    }

    @Test func liensDangereuxRetires() {
        #expect(RichText.safeLink("javascript:alert(1)") == nil)
        #expect(RichText.safeLink("file:///etc/passwd") == nil)
        #expect(RichText.safeLink("moi@exemple.fr") == "mailto:moi@exemple.fr")
        let html = RichText.html([RichParagraph(runs: [RichRun("x", link: "javascript:alert(1)")])])
        #expect(!html.contains("javascript"))
    }

    @Test func versionTexte() {
        #expect(RichText.plain(sample).components(separatedBy: "\n").prefix(7) == ["Bonjour Julie <ok>", "1. Vos fils", "• marque", "• nuancier", "1. un", "2. deux", "> cité"])
    }

    @Test func miseEnPageAutomatiqueParRegles() {
        let text = """
            Bonjour Zohra,

            1. Vos fils à broder
            L'application choisit le fil le plus proche.
            - La marque et la gamme
            - Le nuancier numérique

            Vos machines
            Le modèle et le format accepté.
            1. Brother
            2. Tajima
            """
        let kinds = RichText.autoKinds(text).map { "\($0.kind.rawValue):\($0.text)" }
        #expect(kinds == ["paragraph:Bonjour Zohra,", "paragraph:", "subtitle:1. Vos fils à broder", "paragraph:L'application choisit le fil le plus proche.",
                          "bullet:La marque et la gamme", "bullet:Le nuancier numérique", "paragraph:", "subtitle:Vos machines",
                          "paragraph:Le modèle et le format accepté.", "numbered:Brother", "numbered:Tajima"])
    }

    @Test func grasSeulementSurDesMotsPresents() {
        let p = RichParagraph(runs: [RichRun("Le nuancier numérique de la marque")])
        let out = RichText.emphasize(["nuancier numérique", "inventé", "Le nuancier numérique de la marque"], in: p)
        #expect(out.text == p.text)
        #expect(out.runs.map(\.bold) == [false, true, false])
        #expect(out.runs[1].text == "nuancier numérique")
    }

    @Test func titresNumerotes() {
        let mail = ["Bonjour Julie,", "", "1. Vos fils à broder", "L'application choisit le fil le plus proche.", "- La marque", "",
                    "2. Le nuancier", "Il suit chaque couleur.", "", "Étapes :", "1. Ouvrir", "2. Choisir", "3. Broder"]
        #expect(RichText.numberedIsHeading(mail, at: 2))
        #expect(RichText.numberedIsHeading(mail, at: 6))
        #expect(!RichText.numberedIsHeading(mail, at: 10))
        #expect(!RichText.numberedIsHeading(mail, at: 12))  // dernière ligne : rien ne suit
        let kinds = RichText.autoKinds(mail.joined(separator: "\n")).map(\.kind)
        #expect(kinds.filter { $0 == .subtitle }.count == 2)
        #expect(kinds.filter { $0 == .numbered }.count == 3)
    }
}
