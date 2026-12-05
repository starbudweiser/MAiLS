import Foundation

/// Traduire la version mise en page d'un message : seuls les textes entre les balises changent, la mise en page reste.
public enum HTMLTranslation {
    /// Morceaux de texte visibles, décodés, sans les espaces autour ; chaque texte n'apparaît qu'une fois.
    public static func texts(in html: String) -> [String] {
        var seen = Set<String>(), found: [String] = []
        walk(html) { raw in
            let text = clean(raw)
            if worthTranslating(text), seen.insert(text).inserted { found.append(text) }
            return nil
        }
        return found
    }

    /// Remplace chaque texte par sa traduction ; les espaces autour et les textes non traduits restent tels quels.
    public static func apply(_ translations: [String: String], to html: String) -> String {
        walk(html) { raw in
            let text = clean(raw)
            guard let translated = translations[text], translated != text else { return nil }
            let lead = raw.prefix { $0.isWhitespace }, trail = String(raw.reversed().prefix { $0.isWhitespace }.reversed())
            return lead + escape(translated) + trail
        }
    }

    private static func clean(_ raw: Substring) -> String {
        HTMLTokenizer.decodeEntities(String(raw))
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Au moins une lettre : les nombres, prix et ponctuations ne partent pas à la traduction.
    private static func worthTranslating(_ text: String) -> Bool {
        text.unicodeScalars.contains { CharacterSet.letters.contains($0) }
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }

    /// Éléments dont le contenu n'est pas du texte lu.
    private static let skipped = ["head", "style", "script", "title", "noscript", "template", "textarea", "svg"]

    /// Parcourt les textes hors balises ; `change` rend le remplaçant ou nil. Rend le HTML reconstruit.
    @discardableResult
    private static func walk(_ html: String, _ change: (Substring) -> String?) -> String {
        var out = "", i = html.startIndex
        out.reserveCapacity(html.utf8.count)
        while i < html.endIndex {
            guard let lt = html[i...].firstIndex(of: "<") else {
                let rest = html[i...]
                out += change(rest) ?? String(rest)
                break
            }
            if lt > i {
                let text = html[i..<lt]
                out += change(text) ?? String(text)
            }
            // Commentaire : recopié tel quel.
            if html[lt...].hasPrefix("<!--") {
                let end = html.range(of: "-->", range: lt..<html.endIndex)?.upperBound ?? html.endIndex
                out += html[lt..<end]; i = end; continue
            }
            let gt = html[lt...].firstIndex(of: ">").map { html.index(after: $0) } ?? html.endIndex
            let tag = html[lt..<gt]
            out += tag
            i = gt
            let name = tag.dropFirst().prefix { $0.isLetter || $0.isNumber }.lowercased()
            if !tag.hasPrefix("</"), !tag.hasSuffix("/>"), skipped.contains(name),
               let close = html.range(of: "</\(name)", options: .caseInsensitive, range: i..<html.endIndex) {
                out += html[i..<close.lowerBound]
                i = close.lowerBound
            }
        }
        return out
    }
}
