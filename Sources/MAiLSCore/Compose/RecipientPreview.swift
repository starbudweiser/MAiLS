import Foundation

/// Le logiciel dans lequel on simule la lecture (maquette `maquettes/apercu_destinataire.html`).
public enum PreviewClient: String, CaseIterable, Sendable, Codable {
    case apple, gmail, outlook, plain
}

public enum PreviewAppearance: String, CaseIterable, Sendable, Codable {
    case light, dark
}

/// Ce qui mérite d'être signalé avant l'envoi.
public enum PreviewWarning: Sendable, Equatable {
    /// Poids total au-delà de la limite courante des messageries (en Mo, arrondi).
    case heavy(megabytes: Int)
    /// Pas de version HTML : le message part en texte seul.
    case plainOnly
    /// Des images jointes que ce logiciel place où il veut, hors du texte.
    case imagesPlacedByClient(PreviewClient)
    /// Le logiciel choisi n'affiche que du texte : mise en page et images disparaissent.
    case textOnlyClient
}

/// Rend un message prêt à partir comme le verrait son destinataire. Pur : ne touche ni au réseau ni au disque.
public enum RecipientPreview {
    /// Poids au-delà duquel on prévient (Gmail refuse 25 Mo, d'autres bien moins).
    public static let heavyLimit = 20 * 1_048_576

    public struct Labels: Sendable {
        public var from: String
        public var to: String
        public var subject: String
        public var attachments: String
        public init(from: String, to: String, subject: String, attachments: String) {
            self.from = from; self.to = to; self.subject = subject; self.attachments = attachments
        }
    }

    /// Octets du message une fois encodé en MIME (base64 : environ un tiers de plus).
    public static func encodedSize(_ message: OutgoingMessage) -> Int {
        let raw = message.attachments.reduce(0) { $0 + $1.data.count }
        return raw / 3 * 4 + message.text.utf8.count + (message.html?.utf8.count ?? 0)
    }

    public static func warnings(for message: OutgoingMessage, client: PreviewClient) -> [PreviewWarning] {
        var out: [PreviewWarning] = []
        let size = encodedSize(message)
        if size > heavyLimit { out.append(.heavy(megabytes: (size + 524_288) / 1_048_576)) }
        if message.html == nil { out.append(.plainOnly) }
        if client == .plain { out.append(.textOnlyClient) }
        else if looseImages(in: message) { out.append(.imagesPlacedByClient(client)) }
        return out
    }

    /// Pièces jointes images qui ne sont pas appelées par le HTML : le logiciel du destinataire les place lui-même.
    static func looseImages(in message: OutgoingMessage) -> Bool {
        message.attachments.contains { $0.contentID == nil && $0.mimeType.hasPrefix("image/") }
    }

    public static func document(for message: OutgoingMessage, client: PreviewClient, appearance: PreviewAppearance, labels: Labels) -> String {
        let dark = appearance == .dark
        let skin = Skin(client: client, dark: dark)
        let header = """
        <div class="hd"><b>\(esc(message.from.name ?? message.from.email))</b>\
        <div>\(esc(labels.to)) \(esc(message.to.map(\.email).joined(separator: ", ")))</div>\
        <div class="s">\(esc(message.subject.isEmpty ? "—" : message.subject))</div></div>
        """
        var body: String
        if client == .plain {
            body = "<pre>\(esc(message.text))</pre>"
            if !message.attachments.isEmpty {
                let lines = message.attachments.filter { $0.contentID == nil }
                    .map { "[\(esc($0.filename)) — \(size($0.data.count))]" }.joined(separator: "<br>")
                if !lines.isEmpty { body += "<pre>\(esc(labels.attachments)) :<br>\(lines)</pre>" }
            }
        } else {
            body = "<div class=\"msg\">\(inline(message))</div>"
            body += attachmentsHTML(message, client: client, title: labels.attachments)
        }
        return """
        <!doctype html><html><head><meta charset="utf-8">\
        <style>\(skin.css)</style></head><body>\(header)<div class="bd">\(body)</div></body></html>
        """
    }

    // MARK: Corps

    /// Le HTML du message sans son enveloppe, images appelées par `cid:` remplacées par leurs données.
    static func inline(_ message: OutgoingMessage) -> String {
        guard var html = message.html else {
            return "<div style=\"white-space:pre-wrap\">\(esc(message.text))</div>"
        }
        if let start = html.range(of: "<body", options: .caseInsensitive), let close = html[start.upperBound...].firstIndex(of: ">") {
            html = String(html[html.index(after: close)...])
        }
        if let end = html.range(of: "</body>", options: [.caseInsensitive, .backwards]) { html = String(html[..<end.lowerBound]) }
        for file in message.attachments {
            guard let id = file.contentID else { continue }
            let url = "data:\(file.mimeType);base64,\(file.data.base64EncodedString())"
            html = html.replacingOccurrences(of: "cid:\(id)", with: url)
        }
        return html
    }

    // MARK: Pièces jointes

    static func attachmentsHTML(_ message: OutgoingMessage, client: PreviewClient, title: String) -> String {
        let files = message.attachments.filter { $0.contentID == nil }
        guard !files.isEmpty else { return "" }
        switch client {
        case .apple:
            // Apple Mail montre les images à la suite du texte, en grand ; les autres fichiers en icône.
            let parts = files.map { file -> String in
                if file.mimeType.hasPrefix("image/") {
                    return "<div class=\"big\"><img src=\"data:\(file.mimeType);base64,\(file.data.base64EncodedString())\"></div>"
                }
                return "<div class=\"chip\">\(esc(file.filename)) <span>\(size(file.data.count))</span></div>"
            }
            return "<div class=\"att\">\(parts.joined())</div>"
        case .gmail:
            let cards = files.map { file -> String in
                let thumb = file.mimeType.hasPrefix("image/")
                    ? "<img class=\"th\" src=\"data:\(file.mimeType);base64,\(file.data.base64EncodedString())\">" : ""
                return "<div class=\"card\">\(thumb)<div>\(esc(file.filename))<span>\(size(file.data.count))</span></div></div>"
            }
            return "<div class=\"att\"><div class=\"t\">\(esc(title)) (\(files.count))</div><div class=\"cards\">\(cards.joined())</div></div>"
        default:
            let chips = files.map { "<div class=\"chip\">\(esc($0.filename)) <span>\(size($0.data.count))</span></div>" }
            return "<div class=\"att\"><div class=\"t\">\(esc(title))</div>\(chips.joined())</div>"
        }
    }

    // MARK: Style

    struct Skin {
        let client: PreviewClient
        let dark: Bool

        var css: String {
            let bg = dark ? (client == .gmail ? "#131314" : "#1e1e1e") : "#ffffff"
            let fg = dark ? "#e8e8e8" : "#1d1d1f"
            let line = dark ? "#ffffff22" : "#00000018"
            let chip = dark ? "#ffffff14" : "#0000000a"
            let font: String
            switch client {
            case .apple: font = "-apple-system,Helvetica,Arial,sans-serif"
            case .gmail: font = "Roboto,Arial,sans-serif"
            case .outlook: font = "Calibri,'Segoe UI',Arial,sans-serif"
            case .plain: font = "Menlo,monospace"
            }
            return """
            html{color-scheme:\(dark ? "dark" : "light")}\
            body{margin:0;background:\(bg);color:\(fg);font:14px \(font)}\
            .hd{padding:12px 16px;border-bottom:1px solid \(line);font-size:12px;line-height:1.5}\
            .hd b{font-size:14px;display:block}.hd .s{font-weight:600;font-size:13px;margin-top:2px}\
            .bd{padding:16px}pre{white-space:pre-wrap;font:12px Menlo,monospace;margin:0 0 12px}\
            img{max-width:100%;height:auto}.big img{display:block;margin:12px 0;border-radius:2px}\
            .att{margin-top:16px;padding-top:10px;border-top:1px solid \(line)}.att .t{font-size:12px;opacity:.7;margin-bottom:6px}\
            .chip{display:inline-block;background:\(chip);border-radius:6px;padding:5px 9px;margin:0 6px 6px 0;font-size:12px}\
            .chip span,.card span{opacity:.6;margin-left:6px;font-size:11px}\
            .cards{display:flex;gap:8px;flex-wrap:wrap}.card{border:1px solid \(line);border-radius:8px;overflow:hidden;width:150px;font-size:12px}\
            .card>div{padding:6px 8px}.card span{display:block;margin:2px 0 0}.th{display:block;width:150px;height:90px;object-fit:cover;max-width:none}
            """
        }
    }

    // MARK: Utilitaires

    static func esc(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func size(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}
