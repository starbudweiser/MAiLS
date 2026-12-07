import Foundation

/// Message auquel on répond (maquette `maquettes/citation.html`) : gardé à part du texte écrit, il s'affiche en carte
/// dans le panneau d'écriture et part en citation HTML (`blockquote type="cite"`) avec sa mise en page d'origine.
public struct QuotedMessage: Sendable, Equatable, Codable {
    /// « Le 7 déc. 2026 à 17:40, Léa a écrit : », déjà traduit.
    public var header: String
    public var author: String
    /// Date courte, pour la carte et les extraits.
    public var date: String
    /// Texte du message (affichage Lecture), pour l'aperçu, les extraits et la version texte.
    public var text: String
    /// Contenu HTML à citer : le corps du message nettoyé, sans feuille de style ni grosse image.
    public var html: String
    /// Faux : la carte ne sert qu'à choisir des extraits (piste C), le message entier ne part pas.
    public var included: Bool

    public init(header: String, author: String, date: String, text: String, originalHTML: String?, included: Bool = true) {
        self.header = header
        self.author = author
        self.date = date
        self.text = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\r\n", with: "\n")
        self.html = originalHTML.map(Self.quotable) ?? Self.escapedParagraphs(self.text)
        self.included = included
    }

    /// Paragraphes du texte, pour les citer un par un.
    public var paragraphs: [String] {
        text.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// Version texte : la ligne d'en-tête puis chaque ligne précédée de « > ».
    public var plainQuoted: String {
        "\(header)\n" + text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.hasPrefix(">") ? ">\($0)" : "> \($0)" }.joined(separator: "\n")
    }

    /// Version HTML, pour l'envoi : en-tête discret puis la citation avec un filet bleu pâle.
    public var blockquote: String {
        let headerStyle = "font-family:-apple-system,Helvetica,Arial,sans-serif;font-size:13px;color:#777777;margin:0 0 6px"
        let quoteStyle = "margin:0;padding:0 0 0 12px;border-left:3px solid #9CB8D6"
        return "<div style=\"\(headerStyle)\">\(Self.escaped(header))</div><blockquote type=\"cite\" style=\"\(quoteStyle)\">\(html)</blockquote>"
    }

    /// Document complet pour l'aperçu dans le panneau (fond blanc d'origine, que l'affichage peut teinter).
    public var previewDocument: String {
        """
        <!doctype html><html><head><meta charset="utf-8">\
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data: cid:; style-src 'unsafe-inline'">\
        <style>:root{color-scheme:light}body{margin:12px;font:13px/1.5 -apple-system,sans-serif;color:#222;background:#fff;word-wrap:break-word}\
        img{max-width:100%;height:auto}table{max-width:100%}</style></head><body>\(html)</body></html>
        """
    }

    // MARK: Nettoyage

    /// Poids maximal d'une image intégrée gardée dans la citation : au-delà, elle alourdirait la réponse.
    static let maxImageBytes = 100_000

    /// Corps du HTML déjà nettoyé par `HTMLSanitizer` : sans `<head>`, sans feuilles de style (elles s'appliqueraient à toute
    /// la réponse), sans images intégrées trop lourdes.
    static func quotable(_ document: String) -> String {
        var body = document
        if let open = body.range(of: "<body[^>]*>", options: [.regularExpression, .caseInsensitive]) {
            body = String(body[open.upperBound...])
        }
        if let close = body.range(of: "</body>", options: [.caseInsensitive, .backwards]) {
            body = String(body[..<close.lowerBound])
        }
        body = body.replacingOccurrences(of: "(?is)<style[^>]*>.*?</style>", with: "", options: .regularExpression)
        body = body.replacingOccurrences(of: "(?is)<(meta|link|base|title)[^>]*>", with: "", options: .regularExpression)
        if let images = try? NSRegularExpression(pattern: "(?is)<img[^>]*>") {
            let ns = body as NSString
            var kept = ""
            var last = 0
            for match in images.matches(in: body, range: NSRange(location: 0, length: ns.length)) {
                kept += ns.substring(with: NSRange(location: last, length: match.range.location - last))
                let tag = ns.substring(with: match.range)
                if !(tag.contains("data:") && tag.utf8.count > maxImageBytes) { kept += tag }
                last = NSMaxRange(match.range)
            }
            body = kept + ns.substring(from: last)
        }
        return body.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func escapedParagraphs(_ text: String) -> String {
        text.components(separatedBy: "\n\n").map { "<p>\(escaped($0).replacingOccurrences(of: "\n", with: "<br>"))</p>" }.joined()
    }

    static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }
}
