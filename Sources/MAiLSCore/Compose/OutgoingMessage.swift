import Foundation

/// Un fichier joint, ou une image appelée par le HTML (`contentID`).
public struct OutgoingAttachment: Sendable, Equatable, Codable {
    public var filename: String
    public var mimeType: String
    public var data: Data
    public var contentID: String?

    public init(filename: String, mimeType: String, data: Data, contentID: String? = nil) {
        self.filename = filename
        self.mimeType = mimeType
        self.data = data
        self.contentID = contentID
    }
}

/// Un message prêt à partir : produit les octets RFC 5322 / MIME.
public struct OutgoingMessage: Sendable, Codable {
    public var from: MailAddress
    public var to: [MailAddress]
    public var cc: [MailAddress]
    public var bcc: [MailAddress]
    public var subject: String
    public var text: String
    public var html: String?
    public var attachments: [OutgoingAttachment]
    public var inReplyTo: String?
    public var references: [String]
    public var date: Date
    public var messageID: String

    public init(from: MailAddress, to: [MailAddress], cc: [MailAddress] = [], bcc: [MailAddress] = [], subject: String,
                text: String, html: String? = nil, attachments: [OutgoingAttachment] = [], inReplyTo: String? = nil,
                references: [String] = [], date: Date = Date(), messageID: String? = nil) {
        self.from = from
        self.to = to
        self.cc = cc
        self.bcc = bcc
        self.subject = subject
        self.text = text
        self.html = html
        self.attachments = attachments
        self.inReplyTo = inReplyTo
        self.references = references
        self.date = date
        self.messageID = messageID ?? Self.newMessageID(for: from.email)
    }

    public static func newMessageID(for email: String) -> String {
        let domain = email.split(separator: "@").last.map(String.init) ?? "localhost"
        return "<\(UUID().uuidString.lowercased())@\(token(domain))>"
    }

    /// Destinataires de l'enveloppe SMTP, sans doublon. Les copies cachées ne figurent que là.
    public var recipients: [String] {
        var seen = Set<String>()
        return (to + cc + bcc).map(\.email).filter { seen.insert($0.lowercased()).inserted }
    }

    /// Adresse utilisable telle quelle dans une enveloppe : une seule arobase, ni espace, ni chevron, ni caractère de contrôle.
    public static func isValid(_ email: String) -> Bool {
        let parts = email.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty, email.utf8.count <= 254 else { return false }
        return email.unicodeScalars.allSatisfy { $0.value > 32 && $0.value != 127 && !"<>,;:\"()[]\\".unicodeScalars.contains($0) }
    }

    // MARK: Assemblage

    public func data() -> Data {
        var head: [String] = []
        head.append("Date: \(Self.date(date))")
        head.append(Self.addressHeader("From", [from]))
        if !to.isEmpty { head.append(Self.addressHeader("To", to)) }
        if !cc.isEmpty { head.append(Self.addressHeader("Cc", cc)) }
        head.append("Subject: \(Self.encodedText(subject, first: 9))")
        head.append("Message-ID: \(Self.token(messageID))")
        if let inReplyTo { head.append("In-Reply-To: \(Self.token(inReplyTo))") }
        if !references.isEmpty { head.append("References: " + references.suffix(20).map(Self.token).joined(separator: "\r\n ")) }
        head.append("MIME-Version: 1.0")
        let body = tree()
        let all = head.joined(separator: "\r\n") + "\r\n" + body
        return Data(all.utf8)
    }

    /// Une partie : ses en-têtes, une ligne vide, son contenu (terminé par CRLF).
    private func tree() -> String {
        let inline = attachments.filter { $0.contentID != nil }
        let files = attachments.filter { $0.contentID == nil }
        var content = Self.textPart(text, subtype: "plain")
        if let html {
            var rich = Self.textPart(html, subtype: "html")
            if !inline.isEmpty { rich = Self.multipart("related", [rich] + inline.map(Self.filePart)) }
            content = Self.multipart("alternative", [content, rich])
        }
        let extra = files + (html == nil ? inline : [])
        return extra.isEmpty ? content : Self.multipart("mixed", [content] + extra.map(Self.filePart))
    }

    private static func multipart(_ subtype: String, _ parts: [String]) -> String {
        let boundary = "mx-\(UUID().uuidString.lowercased())"
        let joined = parts.map { "--\(boundary)\r\n\($0)" }.joined()
        return "Content-Type: multipart/\(subtype); boundary=\"\(boundary)\"\r\n\r\n\(joined)--\(boundary)--\r\n"
    }

    private static func textPart(_ text: String, subtype: String) -> String {
        "Content-Type: text/\(subtype); charset=utf-8\r\nContent-Transfer-Encoding: quoted-printable\r\n\r\n\(quotedPrintable(text))\r\n"
    }

    private static func filePart(_ file: OutgoingAttachment) -> String {
        let type = token(file.mimeType).contains("/") ? token(file.mimeType) : "application/octet-stream"
        let clean = String(file.filename.unicodeScalars.filter { $0.value >= 32 && $0.value != 127 && $0 != "\"" && $0 != "\\" })
        let name = clean.isEmpty ? "fichier" : clean
        let ascii = name.allSatisfy(\.isASCII)
        let parameter: String
        if ascii {
            parameter = "filename=\"\(name)\""
        } else {
            let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_")
            parameter = "filename*=utf-8''\(name.addingPercentEncoding(withAllowedCharacters: allowed) ?? "fichier")"
        }
        var lines = ["Content-Type: \(type)", "Content-Transfer-Encoding: base64"]
        if let id = file.contentID {
            lines.append("Content-ID: <\(token(id))>")
            lines.append("Content-Disposition: inline;\r\n \(parameter)")
        } else {
            lines.append("Content-Disposition: attachment;\r\n \(parameter)")
        }
        let encoded = file.data.base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])
        return lines.joined(separator: "\r\n") + "\r\n\r\n" + encoded + "\r\n"
    }

    // MARK: Encodages

    /// Aucune valeur d'en-tête ne peut ouvrir une nouvelle ligne.
    private static func token(_ value: String) -> String {
        String(value.unicodeScalars.filter { $0.value >= 32 && $0.value != 127 })
    }

    /// Texte libre d'un en-tête : tel quel s'il est court et en ASCII, sinon en mots encodés (RFC 2047) repliés.
    static func encodedText(_ value: String, first: Int) -> String {
        let clean = token(value.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\t", with: " "))
        if clean.allSatisfy(\.isASCII), clean.utf8.count + first <= 76, !clean.contains("=?") { return clean }
        var words: [String] = []
        var chunk = ""
        for scalar in clean.unicodeScalars {
            if chunk.utf8.count + String(scalar).utf8.count > 39 {
                words.append(chunk)
                chunk = ""
            }
            chunk.unicodeScalars.append(scalar)
        }
        if !chunk.isEmpty { words.append(chunk) }
        return words.map { "=?utf-8?B?\(Data($0.utf8).base64EncodedString())?=" }.joined(separator: "\r\n ")
    }

    private static func addressHeader(_ name: String, _ addresses: [MailAddress]) -> String {
        let list = addresses.map { address -> String in
            let email = token(address.email)
            guard let display = address.name.map(token), !display.isEmpty else { return email }
            if display.allSatisfy({ $0.isASCII }), !display.contains("=?") {
                let escaped = display.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
                return "\"\(escaped)\" <\(email)>"
            }
            return "\(encodedText(display, first: 40)) <\(email)>"
        }
        return "\(name): " + list.joined(separator: ",\r\n ")
    }

    /// Quoted-printable : lignes de 76 caractères au plus, fins de ligne CRLF.
    static func quotedPrintable(_ text: String) -> String {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        return normalized.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            let bytes = Array(line.utf8)
            var out = ""
            var width = 0
            for (index, byte) in bytes.enumerated() {
                let blankAtEnd = (byte == 32 || byte == 9) && index == bytes.count - 1
                let plain = (byte >= 33 && byte <= 126 && byte != 61) || ((byte == 32 || byte == 9) && !blankAtEnd)
                let piece = plain ? String(UnicodeScalar(byte)) : String(format: "=%02X", byte)
                if width + piece.count > 75 {
                    out += "=\r\n"
                    width = 0
                }
                out += piece
                width += piece.count
            }
            return out
        }.joined(separator: "\r\n")
    }

    private static func date(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, d MMM yyyy HH:mm:ss Z"
        return formatter.string(from: date)
    }
}
