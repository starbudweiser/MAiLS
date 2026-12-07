import Foundation
import NIOIMAPCore

extension IMAPSession {
    /// Lit la structure des messages (aucun fichier téléchargé) : leurs pièces jointes et la partie de texte de leur aperçu.
    public func fetchAttachmentList(uids: ClosedRange<UInt32>) async throws -> (attachments: [UInt32: [AttachmentMeta]], texts: [UInt32: TextPartRef]) {
        let set = LastCommandSet<UID>.range(
            MessageIdentifierRange(UID(rawValue: uids.lowerBound)...UID(rawValue: uids.upperBound)))
        return try await connection.send(.uidFetch(set, [.uid, .bodyStructure(extensions: true)], [])) { _, responses in
            var result: [UInt32: [AttachmentMeta]] = [:]
            var texts: [UInt32: TextPartRef] = [:]
            var uid: UInt32?
            var found: [AttachmentMeta] = []
            var text: TextPartRef?
            for try await response in responses {
                switch response {
                case .fetch(let fetch):
                    switch fetch {
                    case .start:
                        uid = nil
                        found = []
                        text = nil
                    case .startUID(let start):
                        uid = start.rawValue
                        found = []
                        text = nil
                    case .simpleAttribute(.uid(let value)):
                        uid = value.rawValue
                    case .simpleAttribute(.body(.valid(let structure), _)):
                        AttachmentStructure.collect(structure, into: &found)
                        text = AttachmentStructure.textPart(structure)
                    case .finish:
                        if let uid, !found.isEmpty { result[uid] = found }
                        if let uid, let text { texts[uid] = text }
                    default:
                        break
                    }
                case .tagged(let tagged):
                    do { _ = try tagged.getOK() } catch { throw MoteurError.commandFailed("UID FETCH : \(tagged.state)") }
                default:
                    break
                }
            }
            return (result, texts)
        }
    }
}

/// Mêmes choix que `MIMEParser`, appliqués à la structure annoncée par le serveur.
enum AttachmentStructure {
    /// Partie du texte lisible : le premier `text/plain` hors pièce jointe, sinon le premier `text/html`.
    static func textPart(_ structure: BodyStructure) -> TextPartRef? {
        firstText(structure, section: [], html: false, depth: 0) ?? firstText(structure, section: [], html: true, depth: 0)
    }

    private static func firstText(_ structure: BodyStructure, section: [Int], html: Bool, depth: Int) -> TextPartRef? {
        guard depth <= MIMEParser.maxDepth else { return nil }
        switch structure {
        case .multipart(let multipart):
            for (index, part) in multipart.parts.enumerated() {
                if let found = firstText(part, section: section + [index + 1], html: html, depth: depth + 1) { return found }
            }
            return nil
        case .singlepart(let part):
            guard case .text(let text) = part.kind, String(text.mediaSubtype).lowercased() == (html ? "html" : "plain") else { return nil }
            if part.extension?.dispositionAndLanguage?.disposition?.kind.rawValue.lowercased() == "attachment" { return nil }
            let charset = part.fields.parameters.first { $0.key.lowercased() == "charset" }?.value
            let encoding = part.fields.encoding.map { String(describing: $0) } ?? "7bit"
            // Un message simple n'a qu'une partie : sa section est 1.
            return TextPartRef(section: section.isEmpty ? [1] : section, html: html, encoding: encoding, charset: charset)
        }
    }

    static func collect(_ structure: BodyStructure, into result: inout [AttachmentMeta], depth: Int = 0) {
        guard depth <= MIMEParser.maxDepth, result.count < 50 else { return }
        switch structure {
        case .multipart(let multipart):
            for part in multipart.parts { collect(part, into: &result, depth: depth + 1) }
        case .singlepart(let part):
            var type = "application/octet-stream"
            var isText = false
            switch part.kind {
            case .basic(let media): type = "\(String(media.topLevel))/\(String(media.sub))"
            case .text(let text):
                type = "text/\(String(text.mediaSubtype))"
                isText = type == "text/plain" || type == "text/html"
            case .message: type = "message/rfc822"
            }
            let disposition = part.extension?.dispositionAndLanguage?.disposition
            let kind = disposition?.kind.rawValue
            let name = parameter("filename", in: disposition?.parameters.map { ($0.key, $0.value) } ?? [])
                ?? parameter("name", in: part.fields.parameters.map { ($0.key, $0.value) })
            if isText, kind != "attachment", !(name != nil && kind != "inline") { return }
            if part.fields.id != nil, type.hasPrefix("image/"), kind != "attachment" { return }  // image intégrée au texte
            let encoded = part.fields.octetCount
            let size = String(describing: part.fields.encoding).lowercased().contains("base64") ? encoded / 4 * 3 : encoded
            let fallback = type == "message/rfc822" ? "message.eml" : type == "text/calendar" ? "invitation.ics" : "attachment"
            result.append(AttachmentMeta(name: name ?? fallback, contentType: type, size: size))
        }
    }

    /// Les paramètres RFC 2231 (`filename*`, `filename*0`) et les mots encodés RFC 2047.
    private static func parameter(_ key: String, in parameters: [(String, String)]) -> String? {
        let relevant = parameters.filter { $0.0.lowercased() == key || $0.0.lowercased().hasPrefix(key + "*") }
        guard !relevant.isEmpty else { return nil }
        let line = "x; " + relevant.map { name, value in
            name.hasSuffix("*") ? "\(name)=\(value)" : "\(name)=\"\(value.replacingOccurrences(of: "\"", with: "'"))\""
        }.joined(separator: "; ")
        return MIMEParser.parseParameterized(line).1[key].map { HeaderParser.decodeEncodedWords($0) }
    }
}

extension IMAPSession {
    /// Début d'une même section de plusieurs messages (`UID FETCH … BODY.PEEK[1.1]<0.2048>`), sans les marquer comme lus.
    public func fetchPartStart(uids: [UInt32], section: [Int], bytes: Int) async throws -> [UInt32: [UInt8]] {
        guard !uids.isEmpty, bytes > 0 else { return [:] }
        let ranges = uids.map { MessageIdentifierRange(UID(rawValue: $0)...UID(rawValue: $0)) }
        guard let nonEmpty = MessageIdentifierSetNonEmpty(set: MessageIdentifierSet<UID>(ranges)) else { return [:] }
        let attributes: [FetchAttribute] = [
            .uid, .bodySection(peek: true, SectionSpecifier(part: .init(section), kind: .complete), 0...UInt32(bytes - 1)),
        ]
        return try await connection.send(.uidFetch(.set(nonEmpty), attributes, [])) { _, responses in
            var result: [UInt32: [UInt8]] = [:]
            var uid: UInt32?
            var data: [UInt8] = []
            for try await response in responses {
                switch response {
                case .fetch(let fetch):
                    switch fetch {
                    case .start:
                        uid = nil
                        data = []
                    case .startUID(let start):
                        uid = start.rawValue
                        data = []
                    case .simpleAttribute(.uid(let value)):
                        uid = value.rawValue
                    case .streamingBytes(let buffer):
                        if data.count < bytes { data.append(contentsOf: buffer.readableBytesView.prefix(bytes - data.count)) }
                    case .finish:
                        if let uid, !data.isEmpty { result[uid] = data }
                    default:
                        break
                    }
                case .tagged(let tagged):
                    do { _ = try tagged.getOK() } catch { throw MoteurError.commandFailed("UID FETCH BODY[part] : \(tagged.state)") }
                default:
                    break
                }
            }
            return result
        }
    }
}
