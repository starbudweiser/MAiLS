import Foundation

/// Fond « papier » des messages, pour reposer les yeux : à l'affichage seulement, les fonds blancs (ou presque) du HTML prennent
/// une teinte crème ou beige. Le message lui-même n'est pas touché : l'impression et l'export PDF restent en blanc.
public enum PaperTint {
    /// Remplace chaque fond blanc par `paper` (« #rrggbb ») : attribut `bgcolor`, propriétés CSS `background` et
    /// `background-color` (styles en ligne et feuilles `<style>`). Les autres couleurs, le texte et les images ne changent pas.
    public static func apply(_ html: String, paper: String) -> String {
        var out = replace(in: html, pattern: #"(?i)(\bbgcolor\s*=\s*["']?)([#a-z0-9(),.\s]+?)(?=["'\s>])"#, paper: paper)
        out = replace(in: out, pattern: #"(?i)(\bbackground(?:-color)?\s*:[^;"'}<]*?)(#[0-9a-f]{6}\b|#[0-9a-f]{3}\b|\bwhite\b|rgba?\([^)]*\))"#, paper: paper)
        return out
    }

    /// Couleur blanche ou presque (chaque canal ≥ 250, opaque) : seules celles-là sont teintées.
    static func isWhite(_ value: String) -> Bool {
        let v = value.lowercased().replacingOccurrences(of: " ", with: "")
        if v == "white" { return true }
        if v.hasPrefix("#") {
            var hex = String(v.dropFirst())
            if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
            guard hex.count == 6, let n = Int(hex, radix: 16) else { return false }
            return [(n >> 16) & 0xFF, (n >> 8) & 0xFF, n & 0xFF].allSatisfy { $0 >= 250 }
        }
        if v.hasPrefix("rgb"), let open = v.firstIndex(of: "("), let close = v.lastIndex(of: ")") {
            let parts = v[v.index(after: open)..<close].split(separator: ",").map(String.init)
            guard parts.count >= 3 else { return false }
            let channels = parts.prefix(3).compactMap { Double($0) }
            guard channels.count == 3, channels.allSatisfy({ $0 >= 250 }) else { return false }
            if parts.count == 4 { return (Double(parts[3]) ?? 0) >= 1 }
            return true
        }
        return false
    }

    private static func replace(in text: String, pattern: String, paper: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let ns = text as NSString
        var result = ""
        var last = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let color = match.range(at: 2)
            guard isWhite(ns.substring(with: color)) else { continue }
            result += ns.substring(with: NSRange(location: last, length: color.location - last)) + paper
            last = color.location + color.length
        }
        return result + ns.substring(from: last)
    }
}
