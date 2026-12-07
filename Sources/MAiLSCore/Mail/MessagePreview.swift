import Foundation

/// La partie de texte d'un message choisie pour son aperçu, d'après la structure annoncée par le serveur.
public struct TextPartRef: Sendable, Hashable {
    /// Numéro de section IMAP (`1`, `1.2`…).
    public var section: [Int]
    public var html: Bool
    public var encoding: String
    public var charset: String?

    public init(section: [Int], html: Bool, encoding: String, charset: String?) {
        self.section = section
        self.html = html
        self.encoding = encoding.lowercased()
        self.charset = charset
    }

    /// Octets demandés au serveur : le HTML commence souvent par des styles.
    public var byteLimit: Int { html ? 6 * 1024 : 2 * 1024 }
}

/// Début du texte d'un message, sur une ligne, pour la liste en lignes larges.
public enum MessagePreview {
    public static let maxLength = 220

    /// Octets du début de la partie (coupés n'importe où) → aperçu, ou `nil` si rien de lisible.
    public static func make(from bytes: [UInt8], part: TextPartRef) -> String? {
        var body = ArraySlice(bytes)
        if part.encoding == "base64" {
            // Un base64 coupé : on ne garde que des quadruplets entiers.
            let cleaned = body.filter { !($0 == 0x0A || $0 == 0x0D || $0 == 0x20 || $0 == 0x09) }
            body = ArraySlice(cleaned.prefix(cleaned.count / 4 * 4))
        }
        var decoded = MIMEParser.decodeTransfer(body, encoding: part.encoding)
        let charset = part.charset?.lowercased()
        if charset == nil || charset == "utf-8" || charset == "utf8" { decoded = dropIncompleteUTF8(decoded) }
        let text = MIMEParser.decodeText(decoded, charset: part.charset)
        return clean(part.html ? HTMLText.convert(text, maxLinks: 0).text : text)
    }

    /// Texte lisible (déjà décodé) → une ligne : sans citations, espaces resserrés, borné.
    public static func clean(_ text: String) -> String? {
        var kept: [Substring] = []
        for line in text.split(omittingEmptySubsequences: true, whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix(">") { continue }
            if trimmed == "--" { break }  // début de la signature
            kept.append(line)
        }
        let words = kept.joined(separator: " ").split(whereSeparator: { $0.isWhitespace || $0 == "\u{00A0}" || $0 == "\u{200C}" || $0 == "\u{034F}" })
        var out = ""
        for word in words {
            if out.count + word.count + 1 > maxLength { break }
            if !out.isEmpty { out.append(" ") }
            out.append(contentsOf: word)
        }
        return out.isEmpty ? nil : out
    }

    /// Retire une séquence UTF-8 tronquée en fin de tampon (sinon tout passerait en Latin-1).
    static func dropIncompleteUTF8(_ bytes: [UInt8]) -> [UInt8] {
        var end = bytes.count
        var back = 0
        while end - back - 1 >= 0, back < 3, bytes[end - back - 1] & 0xC0 == 0x80 { back += 1 }
        let leadIndex = end - back - 1
        guard leadIndex >= 0 else { return bytes }
        let lead = bytes[leadIndex]
        let needed = lead >= 0xF0 ? 4 : lead >= 0xE0 ? 3 : lead >= 0xC0 ? 2 : 1
        if needed > back + 1 { end = leadIndex }
        return Array(bytes[..<end])
    }
}
