import Foundation
import NIOIMAPCore

extension IMAPSession {
    /// Lit la structure des messages (aucun fichier téléchargé) et rend leurs pièces jointes.
    public func fetchAttachmentList(uids: ClosedRange<UInt32>) async throws -> [UInt32: [AttachmentMeta]] {
        let set = LastCommandSet<UID>.range(
            MessageIdentifierRange(UID(rawValue: uids.lowerBound)...UID(rawValue: uids.upperBound)))
        return try await connection.send(.uidFetch(set, [.uid, .bodyStructure(extensions: true)], [])) { _, responses in
            var result: [UInt32: [AttachmentMeta]] = [:]
            var uid: UInt32?
            var found: [AttachmentMeta] = []
            for try await response in responses {
                switch response {
                case .fetch(let fetch):
                    switch fetch {
                    case .start:
                        uid = nil
                        found = []
                    case .startUID(let start):
                        uid = start.rawValue
                        found = []
                    case .simpleAttribute(.uid(let value)):
                        uid = value.rawValue
                    case .simpleAttribute(.body(.valid(let structure), _)):
                        AttachmentStructure.collect(structure, into: &found)
                    case .finish:
                        if let uid, !found.isEmpty { result[uid] = found }
                    default:
                        break
                    }
                case .tagged(let tagged):
                    do { _ = try tagged.getOK() } catch { throw MoteurError.commandFailed("UID FETCH : \(tagged.state)") }
                default:
                    break
                }
            }
            return result
        }
    }
}

/// Mêmes choix que `MIMEParser`, appliqués à la structure annoncée par le serveur.
enum AttachmentStructure {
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
            let fallback = type == "message/rfc822" ? "message.eml" : type == "text/calendar" ? "invitation.ics" : "pièce-jointe"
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
