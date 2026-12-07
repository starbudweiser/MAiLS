import Foundation

/// Un brouillon, tel que saisi : les destinataires restent du texte jusqu'à l'envoi.
public struct Draft: Sendable, Equatable, Codable {
    public var to = ""
    public var cc = ""
    /// Copie cachée. Optionnel : les brouillons enregistrés avant ce champ restent lisibles.
    public var bcc: String?
    /// Compte d'envoi (`AccountConfig.secretKey`).
    public var accountKey: String?
    public var subject = ""
    public var body = ""
    /// Signature choisie, `nil` : aucune.
    public var signatureID: Int64?
    public var attachments: [OutgoingAttachment] = []
    /// Ligne qui introduit le texte repris : la signature se place avant.
    public var quoteHeader: String?
    public var inReplyTo: String?
    public var references: [String] = []
    /// Message-ID de la dernière version rangée dans « Brouillons » sur le serveur : remplacée au prochain enregistrement, effacée à l'envoi.
    public var serverMessageID: String?
    /// Texte mis en forme (RTF), si la mise en page a servi ; `body` en garde la version texte.
    public var bodyRich: Data?
    /// Message auquel on répond, gardé hors du texte écrit (carte du panneau, citation HTML à l'envoi).
    public var quote: QuotedMessage?

    public init() {}

    /// Rien à garder : ni destinataire, ni objet, ni texte propre, ni pièce jointe.
    public func isEmpty(comparedTo initial: Draft) -> Bool {
        var same = self
        same.signatureID = initial.signatureID
        return same == initial
    }

    public enum Kind: Sendable { case reply, replyAll, forward }

    /// Brouillon de réponse ou de transfert. `quoteHeader` est la ligne qui introduit le texte repris, déjà traduite.
    /// Avec `quote`, une réponse garde le message cité à part : le texte commence vide.
    public static func answering(_ headers: ParsedHeaders, text: String, kind: Kind, ownAddress: String, quoteHeader: String,
                                 quote: QuotedMessage? = nil) -> Draft {
        var draft = Draft()
        draft.quoteHeader = quoteHeader
        let own = ownAddress.lowercased()
        let quoted = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
        switch kind {
        case .forward:
            draft.subject = prefixed("Fwd:", headers.subject, known: ["fwd:", "fw:", "tr:"])
            draft.body = "\n\n\(quoteHeader)\n\(quoted.joined(separator: "\n"))"
        case .reply, .replyAll:
            draft.subject = prefixed("Re:", headers.subject, known: ["re:"])
            if let quote {
                draft.quote = quote
                draft.quoteHeader = nil
            } else {
                draft.body = "\n\n\(quoteHeader)\n" + quoted.map { $0.hasPrefix(">") ? ">\($0)" : "> \($0)" }.joined(separator: "\n")
            }
            // Répondre à son propre message : on écrit à ses destinataires, pas à soi.
            let mine = headers.from?.email.lowercased() == own
            let first = mine ? headers.to : [headers.replyTo ?? headers.from].compactMap { $0 }
            draft.to = list(first)
            if kind == .replyAll {
                var seen = Set(first.map { $0.email.lowercased() } + [own])
                let others = (mine ? headers.cc : headers.to + headers.cc).filter { seen.insert($0.email.lowercased()).inserted }
                draft.cc = list(others)
            }
            draft.inReplyTo = headers.messageID.map(bracketed)
            draft.references = (headers.references + [headers.messageID].compactMap { $0 }).map(bracketed)
        }
        return draft
    }

    /// Découpe un champ de destinataires aux virgules et points-virgules, hors guillemets et chevrons.
    /// Le dernier élément est celui en cours de saisie (vide après un séparateur).
    public static func segments(_ field: String) -> [String] {
        var parts: [String] = [], current = ""
        var quoted = false, angled = false
        for character in field {
            if character == "\"" { quoted.toggle() }
            if !quoted, character == "<" { angled = true }
            if !quoted, character == ">" { angled = false }
            if !quoted, !angled, character == "," || character == ";" {
                parts.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        parts.append(current)
        return parts.map { String($0.drop(while: \.isWhitespace)) }
    }

    /// Adresses d'un champ saisi ; `invalid` reprend ce qui n'est pas une adresse.
    public static func addresses(_ field: String) -> (valid: [MailAddress], invalid: [String]) {
        guard !field.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return ([], []) }
        let parsed = HeaderParser.parseAddresses(field.replacingOccurrences(of: ";", with: ","))
        let valid = parsed.filter { OutgoingMessage.isValid($0.email) }
        var invalid = parsed.filter { !OutgoingMessage.isValid($0.email) }.map { $0.email.isEmpty ? ($0.name ?? "") : $0.email }
        if parsed.isEmpty { invalid = [field] }
        return (valid, invalid)
    }

    private static func list(_ addresses: [MailAddress]) -> String {
        addresses.map { address in
            guard let name = address.name, !name.isEmpty else { return address.email }
            let quoted = name.contains(where: { ",;<>@\"".contains($0) })
            return quoted ? "\"\(name.replacingOccurrences(of: "\"", with: ""))\" <\(address.email)>" : "\(name) <\(address.email)>"
        }.joined(separator: ", ")
    }

    private static func prefixed(_ prefix: String, _ subject: String, known: [String]) -> String {
        let lower = subject.lowercased()
        return known.contains(where: lower.hasPrefix) ? subject : "\(prefix) \(subject)"
    }

    private static func bracketed(_ id: String) -> String { id.hasPrefix("<") ? id : "<\(id)>" }
}

extension Draft {
    /// Pièces jointes d'un brouillon repris du serveur. Les images appelées par le HTML (`cid:`) sont laissées :
    /// ce sont celles de la signature, qui revient à l'envoi.
    public static func resumedAttachments(from raw: [UInt8]) -> [OutgoingAttachment] {
        let listed = MIMEParser.parse(raw).attachments
        return listed.enumerated().compactMap { index, info in
            if info.isInline, info.contentID != nil { return nil }
            guard let bytes = MIMEParser.parse(raw, extract: index).extracted else { return nil }
            let type = info.contentType.isEmpty ? "application/octet-stream" : info.contentType
            return OutgoingAttachment(filename: info.filename, mimeType: type, data: Data(bytes))
        }
    }
}
