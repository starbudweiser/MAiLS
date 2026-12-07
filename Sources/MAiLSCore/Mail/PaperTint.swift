import Foundation

/// Fond « papier » des messages, pour reposer les yeux : à l'affichage seulement, les fonds blancs (ou presque) du HTML prennent
/// une teinte crème ou beige. Le message lui-même n'est pas touché : l'impression et l'export PDF restent en blanc.
public enum PaperTint {
    /// Teinte chaque fond blanc ou très clair d'après `paper` (« #rrggbb ») : attribut `bgcolor`, propriétés CSS `background` et
    /// `background-color` (styles en ligne et feuilles `<style>`). Les autres couleurs, le texte et les images ne changent pas.
    public static func apply(_ html: String, paper: String) -> String {
        var out = replace(in: html, pattern: #"(?i)(\bbgcolor\s*=\s*["']?)([#a-z0-9(),.\s]+?)(?=["'\s>])"#, paper: paper)
        out = replace(in: out, pattern: #"(?i)(\bbackground(?:-color)?\s*:[^;"'}<]*?)(#[0-9a-f]{8}\b|#[0-9a-f]{6}\b|#[0-9a-f]{4}\b|#[0-9a-f]{3}\b|\b(?:white|snow|ghostwhite|whitesmoke|aliceblue)\b|rgba?\([^)]*\))"#, paper: paper)
        return out
    }

    /// Fonds clairs et neutres (blanc, gris ou bleuté très pâles) : chaque canal ≥ 230 et écart entre canaux ≤ 20, opaque.
    /// Les autres couleurs donnent `nil`.
    static func lightChannels(_ value: String) -> [Int]? {
        let v = value.lowercased().replacingOccurrences(of: " ", with: "")
        let named = ["white": "#ffffff", "snow": "#fffafa", "ghostwhite": "#f8f8ff", "whitesmoke": "#f5f5f5", "aliceblue": "#f0f8ff"]
        var channels: [Int]?
        if let hex = named[v] ?? (v.hasPrefix("#") ? v : nil) {
            var digits = String(hex.dropFirst())
            // #rgb, #rgba, #rrggbb, #rrggbbaa : une couleur avec transparence n'est pas un fond plein.
            if digits.count == 3 || digits.count == 4 { digits = digits.map { "\($0)\($0)" }.joined() }
            if digits.count == 8 {
                guard digits.hasSuffix("ff") else { return nil }
                digits = String(digits.prefix(6))
            }
            if digits.count == 6, let n = Int(digits, radix: 16) { channels = [(n >> 16) & 0xFF, (n >> 8) & 0xFF, n & 0xFF] }
        } else if v.hasPrefix("rgb"), let open = v.firstIndex(of: "("), let close = v.lastIndex(of: ")") {
            let parts = v[v.index(after: open)..<close].split(separator: ",").map(String.init)
            if parts.count == 4, (Double(parts[3]) ?? 0) < 1 { return nil }
            let values = parts.prefix(3).compactMap { Double($0) }.map { Int($0.rounded()) }
            if parts.count >= 3, values.count == 3 { channels = values }
        }
        guard let c = channels, c.allSatisfy({ $0 >= 230 && $0 <= 255 }), (c.max() ?? 0) - (c.min() ?? 0) <= 20 else { return nil }
        return c
    }

    /// Teinte une couleur claire : le blanc devient le papier, un gris pâle un papier un peu plus foncé (les contrastes restent).
    static func tinted(_ channels: [Int], paper: String) -> String? {
        let digits = String(paper.dropFirst())
        guard digits.count == 6, let n = Int(digits, radix: 16) else { return nil }
        let p = [(n >> 16) & 0xFF, (n >> 8) & 0xFF, n & 0xFF]
        let mixed = zip(channels, p).map { Int((Double($0) * Double($1) / 255).rounded()) }
        return "#" + mixed.map { String(format: "%02X", $0) }.joined()
    }

    private static func replace(in text: String, pattern: String, paper: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let ns = text as NSString
        var result = ""
        var last = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let color = match.range(at: 2)
            guard let channels = lightChannels(ns.substring(with: color)), let tint = tinted(channels, paper: paper) else { continue }
            result += ns.substring(with: NSRange(location: last, length: color.location - last)) + tint
            last = color.location + color.length
        }
        return result + ns.substring(from: last)
    }
}
