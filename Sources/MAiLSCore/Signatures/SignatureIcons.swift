import AppKit

/// Un pictogramme dessiné en vectoriel dans l'appli, puis converti en PNG (plusieurs messageries n'affichent pas le SVG).
public struct SignatureIcon: Hashable, Sendable {
    /// `phone`, `mobile`, `mail`, `web`, `place`, `calendar`, ou un réseau.
    public var glyph: String
    /// Taille affichée, en points.
    public var size: Int
    public var color: String
    public var background: String?
    public var border: String?
    /// Rayon des coins ; la moitié de la taille donne un disque.
    public var radius: Int

    public init(glyph: String, size: Int, color: String, background: String? = nil, border: String? = nil, radius: Int? = nil) {
        self.glyph = glyph
        self.size = size
        self.color = color
        self.background = background
        self.border = border
        self.radius = radius ?? size / 2
    }

    public var contentID: String {
        let raw = "\(glyph)-\(size)-\(color)-\(background ?? "n")-\(border ?? "n")-\(radius)"
        return "i-" + raw.replacingOccurrences(of: "#", with: "")
    }

    private static let filled: [String: String] = [
        "phone": "M6.6 10.8c1.4 2.8 3.8 5.1 6.6 6.6l2.2-2.2c.3-.3.7-.4 1-.2 1.1.4 2.3.6 3.6.6.6 0 1 .4 1 1V20c0 .6-.4 1-1 1C10.6 21 3 13.4 3 4c0-.6.4-1 1-1h3.5c.6 0 1 .4 1 1 0 1.3.2 2.5.6 3.6.1.3 0 .7-.2 1z",
        "mobile": "M8 2h8a2 2 0 0 1 2 2v16a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2zm0 3v12h8V5zm4 13a1 1 0 1 0 0 2 1 1 0 0 0 0-2z",
        "mail": "M3 5h18a1 1 0 0 1 1 1v12a1 1 0 0 1-1 1H3a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1zm1 3.2V17h16V8.2l-8 5.3zM5.4 7l6.6 4.4L18.6 7z",
        "place": "M12 2a7 7 0 0 1 7 7c0 5-7 13-7 13S5 14 5 9a7 7 0 0 1 7-7zm0 4.5a2.5 2.5 0 1 0 0 5 2.5 2.5 0 0 0 0-5z",
        "linkedin": "M4 9h3.6v11H4zM5.8 3.5a2.1 2.1 0 1 1 0 4.2 2.1 2.1 0 0 1 0-4.2zM10 9h3.4v1.6c.6-1 1.9-1.9 3.7-1.9 3 0 3.9 1.9 3.9 4.8V20h-3.6v-5.8c0-1.5-.3-2.6-1.8-2.6-1.7 0-2 1.2-2 2.7V20H10z",
        "x": "M3.8 4h4.8l3.9 5.4L17.2 4H20l-6.2 7.1L20.5 20h-4.8l-4.2-5.8L6.4 20H3.6l6.6-7.5zm2.9 1.5 9.9 13h1.1l-9.9-13z",
        "facebook": "M13.5 22v-8.5h2.8l.5-3.3h-3.3V8.1c0-1 .5-1.8 1.9-1.8H17V3.4s-1.2-.2-2.4-.2c-2.5 0-4.1 1.5-4.1 4.3v2.7H7.6v3.3h2.9V22z",
        "youtube": "M21.6 7.2a2.5 2.5 0 0 0-1.8-1.8C18.2 5 12 5 12 5s-6.2 0-7.8.4a2.5 2.5 0 0 0-1.8 1.8C2 8.8 2 12 2 12s0 3.2.4 4.8a2.5 2.5 0 0 0 1.8 1.8C5.8 19 12 19 12 19s6.2 0 7.8-.4a2.5 2.5 0 0 0 1.8-1.8c.4-1.6.4-4.8.4-4.8s0-3.2-.4-4.8zM10 15V9l5.2 3z",
        "github": "M12 2C6.5 2 2 6.5 2 12c0 4.4 2.9 8.2 6.8 9.5.5.1.7-.2.7-.5v-1.7c-2.8.6-3.4-1.2-3.4-1.2-.5-1.2-1.1-1.5-1.1-1.5-.9-.6.1-.6.1-.6 1 .1 1.5 1 1.5 1 .9 1.5 2.4 1.1 2.9.8.1-.6.4-1.1.6-1.3-2.2-.3-4.6-1.1-4.6-5 0-1.1.4-2 1-2.7-.1-.2-.4-1.3.1-2.7 0 0 .8-.3 2.8 1a9.4 9.4 0 0 1 5 0c1.9-1.3 2.7-1 2.7-1 .6 1.4.2 2.4.1 2.7.6.7 1 1.6 1 2.7 0 3.9-2.3 4.7-4.6 5 .4.3.7.9.7 1.9V21c0 .3.2.6.7.5A10 10 0 0 0 22 12c0-5.5-4.5-10-10-10z",
        "tiktok": "M13.5 3h3c.3 2.3 1.8 3.8 4 4v3c-1.5 0-2.8-.4-4-1.2V15a6 6 0 1 1-6-6c.3 0 .7 0 1 .1v3.1a3 3 0 1 0 2 2.8z",
        "flickr": "M7 8a4 4 0 1 1 0 8 4 4 0 1 1 0-8zM17 8a4 4 0 1 1 0 8 4 4 0 1 1 0-8z",
        "bluesky": "M12 11C10.9 8.9 8 5 5.2 3.3 2.7 1.8 2 2.5 2 5.2c0 .5.3 4.5.5 5.1.7 2.3 3.1 2.9 5.3 2.5-3.8.6-4.8 2.8-2.7 5 4 4.1 5.7-1 6.1-2.3.1-.2.1-.4.8 0 .4 1.3 2.1 6.4 6.1 2.3 2.1-2.2 1.1-4.4-2.7-5 2.2.4 4.6-.2 5.3-2.5.2-.6.5-4.6.5-5.1 0-2.7-.7-3.4-3.2-1.9C16 5 13.1 8.9 12 11z",
    ]

    private static let stroked: [String: String] = [
        "web": "<circle cx='12' cy='12' r='9'/><path d='M3 12h18M12 3c-5.5 5.5-5.5 12.5 0 18M12 3c5.5 5.5 5.5 12.5 0 18'/>",
        "instagram": "<rect x='3.5' y='3.5' width='17' height='17' rx='5'/><circle cx='12' cy='12' r='4'/><circle cx='17.2' cy='6.8' r='.6'/>",
        "whatsapp": "<path d='M3.5 20.5l1.3-4.3A8.5 8.5 0 1 1 8 19.2z'/><path d='M9 8.5c0 4 2.5 6.5 6.5 6.5l.8-1.8-2.3-1-1 1c-1.5-.6-2.5-1.7-3-3l1-1-1-2.2z'/>",
        "dribbble": "<circle cx='12' cy='12' r='9'/><path d='M5.5 6c5 4 8 9 9.5 14.5M3 12c6 0 12-1.5 15.5-6M9 20.5c2-5 6.5-8 12-7'/>",
        "calendar": "<rect x='3.5' y='5' width='17' height='15.5' rx='3'/><path d='M3.5 10h17M8 2.5v5M16 2.5v5'/>",
        // Lettres tracées : aucune police n'est requise.
        "behance": "<path d='M3 6v12h4.5a3 3 0 0 0 0-6H3m0 0h4a3 3 0 0 0 0-6H3'/><path d='M14 14h7a3.500 3.500 0 1 0-1 2.600M15 8h5'/>",
        "mastodon": "<path d='M4 18V10a3.5 3.5 0 0 1 8 0v5M12 10a3.5 3.5 0 0 1 8 0v8'/>",
    ]

    private func glyphMarkup() -> String {
        if let path = Self.filled[glyph] { return "<path d='\(path)' fill='\(color)' fill-rule='evenodd'/>" }
        let shapes = Self.stroked[glyph] ?? Self.stroked["web"] ?? ""
        return "<g fill='none' stroke='\(color)' stroke-width='1.9' stroke-linecap='round' stroke-linejoin='round'>\(shapes)</g>"
    }

    public func svg(pixels: Int) -> String {
        let boxed = background != nil || border != nil
        let inner = boxed ? Double(size) * 0.58 : Double(size)
        let offset = (Double(size) - inner) / 2
        var out = "<svg xmlns='http://www.w3.org/2000/svg' width='\(pixels)' height='\(pixels)' viewBox='0 0 \(size) \(size)'>"
        if boxed {
            let inset = border == nil ? 0.0 : 0.75
            out += "<rect x='\(inset)' y='\(inset)' width='\(Double(size) - inset * 2)' height='\(Double(size) - inset * 2)' rx='\(radius)' fill='\(background ?? "none")'"
            if let border { out += " stroke='\(border)' stroke-width='1.5'" }
            out += "/>"
        }
        out += "<g transform='translate(\(offset) \(offset)) scale(\(inner / 24))'>\(glyphMarkup())</g></svg>"
        return out
    }

    /// PNG à trois fois la taille affichée.
    public func png(scale: Int = 3) -> Data? {
        let pixels = size * scale
        guard let image = NSImage(data: Data(svg(pixels: pixels).utf8)) else { return nil }
        return SignatureImages.png(width: pixels, height: pixels) { rect in
            image.draw(in: rect)
        }
    }
}
