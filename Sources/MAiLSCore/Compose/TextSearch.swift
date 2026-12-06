import Foundation

/// Chercher et remplacer dans le texte d'un message en cours d'écriture. Les plages sont des `NSRange` : celles de la vue de texte.
public enum TextSearch {
    public struct Options: Sendable, Equatable {
        public var caseSensitive: Bool
        public var wholeWord: Bool
        public init(caseSensitive: Bool = false, wholeWord: Bool = false) {
            self.caseSensitive = caseSensitive
            self.wholeWord = wholeWord
        }
    }

    private static func expression(_ query: String, _ options: Options) -> NSRegularExpression? {
        guard !query.isEmpty else { return nil }
        var pattern = NSRegularExpression.escapedPattern(for: query)
        if options.wholeWord { pattern = "(?<![\\p{L}\\p{N}_])" + pattern + "(?![\\p{L}\\p{N}_])" }
        return try? NSRegularExpression(pattern: pattern, options: options.caseSensitive ? [] : [.caseInsensitive])
    }

    public static func ranges(of query: String, in text: String, options: Options = Options()) -> [NSRange] {
        guard let regex = expression(query, options) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map(\.range)
    }

    /// Remplace une occurrence (celle que la barre montre).
    public static func replacing(_ range: NSRange, with replacement: String, in text: String) -> String {
        guard let swiftRange = Range(range, in: text) else { return text }
        return text.replacingCharacters(in: swiftRange, with: replacement)
    }

    /// Remplace tout ; rend aussi le nombre de remplacements.
    public static func replacingAll(_ query: String, with replacement: String, in text: String, options: Options = Options()) -> (text: String, count: Int) {
        guard let regex = expression(query, options) else { return (text, 0) }
        let range = NSRange(text.startIndex..., in: text)
        let count = regex.numberOfMatches(in: text, range: range)
        let template = NSRegularExpression.escapedTemplate(for: replacement)
        return (regex.stringByReplacingMatches(in: text, range: range, withTemplate: template), count)
    }
}
