import Foundation

/// Un message prêt à afficher : mode lecture (texte épuré) et version « originale » nettoyée.
public struct ReadableMessage: Sendable {
    public var headers: ParsedHeaders
    /// Mode lecture : texte épuré.
    public var readingText: String
    /// Liens du message, avec leur adresse réelle (V0 : affichés sous le texte, jamais cliquables dans le texte).
    public var links: [HTMLText.Link]
    /// Version « originale » : HTML nettoyé et protégé (sans script, sans contenu distant).
    public var originalHTML: String
    public var hasHTML: Bool
    public var blockedRemoteCount: Int
    public var trackingPixelCount: Int
    public var trackers: [Tracker] = []
    /// Images distantes bloquées, à télécharger si l'utilisateur le demande.
    public var remoteImages: [String] = []
    public var attachments: [AttachmentInfo]
    public var truncated: Bool

    public static func make(from raw: [UInt8], remoteImages: [String: InlineImage] = [:]) -> ReadableMessage {
        let parsed = MIMEParser.parse(raw)
        let hasHTML = !parsed.html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let plain = HTMLText.tidyPlain(parsed.plainText)

        let reading: String
        var links: [HTMLText.Link] = []
        if hasHTML {
            let converted = HTMLText.convert(parsed.html)
            links = converted.links
            // Le texte brut de l'expéditeur prime s'il existe et n'est pas un simple avis (« activez le HTML »).
            reading = plain.count >= 20 ? plain : converted.text
        } else {
            reading = plain
        }
        if links.isEmpty { links = plainLinks(in: reading) }

        let original: SanitizedHTML
        if hasHTML { original = HTMLSanitizer.sanitize(parsed.html, inlineImages: parsed.inlineImages, remoteImages: remoteImages) }
        else { original = SanitizedHTML(html: HTMLSanitizer.wrapPlain(plain), blockedRemote: 0, trackingPixels: 0) }

        var message = ReadableMessage(
            headers: parsed.headers, readingText: reading, links: links, originalHTML: original.html, hasHTML: hasHTML,
            blockedRemoteCount: original.blockedRemote, trackingPixelCount: original.trackingPixels,
            attachments: parsed.attachments.filter { listed($0, html: parsed.html) }, truncated: parsed.truncated)
        message.trackers = original.trackers
        message.remoteImages = original.remoteImages
        return message
    }

    /// Les images intégrées au texte (`cid:`) ne sont pas des pièces jointes, sauf celles qu'on voudra enregistrer : une vraie photo nommée
    /// (Apple Mail joint ainsi les images d'un message) ou une image que le texte n'appelle pas. Les petits logos de signature restent cachés.
    static func listed(_ item: AttachmentInfo, html: String) -> Bool {
        guard item.isInline else { return true }
        guard item.contentType.hasPrefix("image/"), item.filename != "attachment" else { return false }
        let referenced = item.contentID.map { html.localizedCaseInsensitiveContains("cid:\($0)") } ?? false
        if !referenced || item.size >= bigImageSize { return true }
        return item.size >= photoSize && item.filename.range(of: signatureName, options: [.regularExpression, .caseInsensitive]) == nil
    }

    /// Une image de cette taille est une photo, quel que soit son nom (Outlook intègre ses photos sous `image001.png`).
    static let bigImageSize = 150_000
    /// Au-delà, une image intégrée est plutôt une photo qu'un logo.
    static let photoSize = 15_000
    /// Noms que les messageries donnent aux images de signature (Outlook : `image001.png`, `Outlook-xxxx.png`) et aux pictogrammes.
    static let signatureName = "^(image|img)[0-9]{3}\\.|^outlook-|logo|signature|spacer|pixel|banner|facebook|linkedin|twitter|instagram|youtube"

    private static func plainLinks(in text: String, limit: Int = 30) -> [HTMLText.Link] {
        guard let re = try? NSRegularExpression(pattern: "https?://[^\\s<>\"')\\]]+") else { return [] }
        var seen = Set<String>()
        var result: [HTMLText.Link] = []
        for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let r = Range(m.range, in: text) else { continue }
            var url = String(text[r])
            while let last = url.last, ".,;:!?".contains(last) { url.removeLast() }
            if seen.insert(url).inserted { result.append(HTMLText.Link(label: url, url: url)) }
            if result.count >= limit { break }
        }
        return result
    }
}
