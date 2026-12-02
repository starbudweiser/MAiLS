import Foundation

/// Un lien `mailto:` (RFC 6068), pour l'afficher : MAiLS n'envoie pas encore.
public struct Mailto: Sendable, Equatable {
    public var to: [String] = []
    public var cc: [String] = []
    public var subject = ""
    public var body = ""

    public init?(_ url: URL) {
        guard url.scheme?.lowercased() == "mailto" else { return nil }
        let raw = String(url.absoluteString.dropFirst("mailto:".count).prefix(8_000))
        let parts = raw.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        func decode(_ text: String) -> String {
            // Caractères de commande retirés : rien d'invisible ne doit passer dans l'affichage ou le presse-papiers.
            String(String.UnicodeScalarView((text.removingPercentEncoding ?? text).unicodeScalars.filter { $0.value >= 32 || $0 == "\n" }))
        }
        func addresses(_ text: String) -> [String] {
            decode(text).replacingOccurrences(of: "\n", with: "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        to = addresses(parts.first ?? "")
        for field in (parts.count > 1 ? parts[1] : "").split(separator: "&") {
            let pair = field.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard pair.count == 2 else { continue }
            switch pair[0].lowercased() {
            case "to": to += addresses(pair[1])
            case "cc": cc += addresses(pair[1])
            case "subject": subject = decode(pair[1]).replacingOccurrences(of: "\n", with: " ")
            case "body": body = decode(pair[1])
            default: break  // aucun autre en-tête n'est repris
            }
        }
    }
}
