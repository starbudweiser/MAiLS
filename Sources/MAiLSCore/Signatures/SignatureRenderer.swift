import Foundation

/// Une image jointe au message, désignée dans le HTML par `cid:identifiant`.
public struct SignatureAttachment: Sendable, Equatable {
    public var contentID: String
    public var png: Data
    public init(contentID: String, png: Data) {
        self.contentID = contentID
        self.png = png
    }
}

public struct RenderedSignature: Sendable, Equatable {
    public var html: String
    public var text: String
    public var attachments: [SignatureAttachment]

    /// HTML autonome (images incorporées) pour l'aperçu et le presse-papiers.
    public var selfContainedHTML: String {
        attachments.reduce(html) { out, file in
            out.replacingOccurrences(of: "cid:\(file.contentID)\"", with: "data:image/png;base64,\(file.png.base64EncodedString())\"")
        }
    }
}

/// HTML en tableaux avec styles en ligne, version texte, images jointes. Aucun contenu distant.
public struct SignatureRenderer {
    public struct Assets: Sendable {
        public var photo: Data?
        public var logo: Data?
        public init(photo: Data? = nil, logo: Data? = nil) {
            self.photo = photo
            self.logo = logo
        }
    }

    private let profile: SignatureProfile
    private let recipe: StyleRecipe
    private let crop: PhotoCrop
    private let assets: Assets
    private var files: [String: Data] = [:]

    public static func render(_ content: MailSignature.Content, assets: Assets) -> RenderedSignature {
        var renderer = SignatureRenderer(profile: content.profile, recipe: content.recipe, crop: content.crop, assets: assets)
        let html = renderer.body()
        let attachments = renderer.files.sorted { $0.key < $1.key }.map { SignatureAttachment(contentID: $0.key, png: $0.value) }
        return RenderedSignature(html: html, text: plainText(content.profile), attachments: attachments)
    }

    // MARK: Texte

    public static func plainText(_ p: SignatureProfile) -> String {
        var lines = ["-- ", p.name]
        lines.append([p.jobTitle, p.department, p.company].filter { !$0.isEmpty }.joined(separator: " · "))
        lines += [p.phone, p.mobile, p.email, p.website, p.booking, p.address]
        lines += p.networks.filter { !$0.url.isEmpty }.map { "\($0.network.title) : \(link($0.url))" }
        if p.banner.enabled, !p.banner.title.isEmpty { lines.append([p.banner.title, p.banner.subtitle, link(p.banner.url)].filter { !$0.isEmpty }.joined(separator: " · ")) }
        lines.append(p.legal)
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    // MARK: Briques

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// Adresse web complète ; tout autre schéma que http, https, mailto et tel est refusé.
    static func link(_ raw: String) -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return "" }
        let lower = value.lowercased()
        if ["https://", "http://", "mailto:", "tel:"].contains(where: lower.hasPrefix) { return value }
        if let colon = lower.firstIndex(of: ":"), !lower[..<colon].contains("."), !lower[..<colon].contains("/") { return "" }
        return "https://" + value
    }

    private static func color(_ value: String, or fallback: String) -> String {
        value.range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) != nil ? value : fallback
    }

    private var accent: String { Self.color(recipe.accent, or: "#12355b") }
    private var second: String { Self.color(recipe.secondary, or: "#e0a43b") }
    private var titleFont: String { recipe.serif ? "font-family:Georgia,'Times New Roman',serif;" : "font-weight:bold;" }

    private func anchor(_ url: String, _ inner: String, color: String) -> String {
        let target = Self.link(url)
        return target.isEmpty ? inner : "<a href=\"\(Self.escape(target))\" style=\"color:\(color);text-decoration:none\">\(inner)</a>"
    }

    private mutating func image(_ id: String, _ data: Data?, width: Int, height: Int, alt: String = "") -> String {
        guard let data else { return "" }
        files[id] = data
        return "<img src=\"cid:\(id)\" width=\"\(width)\" height=\"\(height)\" alt=\"\(Self.escape(alt))\" style=\"display:block;border:0\">"
    }

    private mutating func icon(_ icon: SignatureIcon, alt: String) -> String {
        image(icon.contentID, icon.png(), width: icon.size, height: icon.size, alt: alt)
    }

    private mutating func photo(_ width: Int, _ height: Int? = nil, shape: PhotoShape? = nil, ring: String? = nil) -> String {
        guard let source = assets.photo else { return "" }
        var framing = crop
        if let shape { framing.shape = shape }
        if ring != nil { framing.ring = true }
        let h = height ?? width
        let data = SignatureImages.photo(source, crop: framing, width: width, height: h, ringColor: ring ?? accent)
        return image("photo-\(width)", data, width: width, height: h, alt: profile.name)
    }

    private mutating func logo(_ side: Int) -> String {
        if let source = assets.logo, let made = SignatureImages.logo(source, maxSide: side) {
            return image("logo-\(side)", made.png, width: made.width, height: made.height, alt: profile.company)
        }
        guard !profile.company.isEmpty else { return "" }
        return image("logo-\(side)", SignatureImages.monogram(profile.company, side: side, color: accent), width: side, height: side, alt: profile.company)
    }

    private enum ContactStyle { case plain, disc, square, hollow }

    private var contacts: [(glyph: String, value: String, url: String)] {
        let p = profile
        return [
            ("phone", p.phone, p.phone.isEmpty ? "" : "tel:" + p.phone.filter { $0.isNumber || $0 == "+" }),
            ("mobile", p.mobile, p.mobile.isEmpty ? "" : "tel:" + p.mobile.filter { $0.isNumber || $0 == "+" }),
            ("mail", p.email, p.email.isEmpty ? "" : "mailto:" + p.email),
            ("web", p.website, p.website),
            ("calendar", p.booking, p.booking),
            ("place", p.address, ""),
        ].filter { !$0.value.isEmpty }
    }

    private mutating func infos(_ style: ContactStyle, glyphColor: String? = nil, textColor: String = "#333333") -> String {
        var rows = ""
        for item in contacts {
            let tint = glyphColor ?? accent
            let pictogram: SignatureIcon = switch style {
            case .plain: SignatureIcon(glyph: item.glyph, size: 13, color: tint)
            case .disc: SignatureIcon(glyph: item.glyph, size: 18, color: "#ffffff", background: accent)
            case .square: SignatureIcon(glyph: item.glyph, size: 19, color: "#ffffff", background: accent, radius: 5)
            case .hollow: SignatureIcon(glyph: item.glyph, size: 18, color: tint, background: "#ffffff")
            }
            rows += "<tr><td style=\"padding:2px 8px 2px 0;vertical-align:middle\">\(icon(pictogram, alt: ""))</td>"
            rows += "<td style=\"padding:2px 0;font-size:11.5px;color:\(textColor);white-space:nowrap;vertical-align:middle\">\(anchor(item.url, Self.escape(item.value), color: textColor))</td></tr>"
        }
        return "<table cellpadding=\"0\" cellspacing=\"0\" border=\"0\">\(rows)</table>"
    }

    private func networkIcon(_ network: SocialNetwork, size: Int, dark: Bool) -> SignatureIcon {
        if dark { return SignatureIcon(glyph: network.rawValue, size: size, color: "#ffffff", background: "#262b34") }
        return switch recipe.iconStyle {
        case .round: SignatureIcon(glyph: network.rawValue, size: size, color: "#ffffff", background: accent)
        case .rounded: SignatureIcon(glyph: network.rawValue, size: size, color: "#ffffff", background: accent, radius: 6)
        case .outline: SignatureIcon(glyph: network.rawValue, size: size, color: accent, background: "#ffffff", border: accent)
        case .brand: SignatureIcon(glyph: network.rawValue, size: size, color: "#ffffff", background: network.brandColor)
        case .glyph: SignatureIcon(glyph: network.rawValue, size: size - 6, color: accent)
        }
    }

    private mutating func networks(_ size: Int, column: Bool = false, dark: Bool = false, onAccent: Bool = false) -> String {
        let links = profile.networks.filter { !$0.url.isEmpty }
        guard !links.isEmpty else { return "" }
        var cells: [String] = []
        for item in links {
            let design = onAccent
                ? SignatureIcon(glyph: item.network.rawValue, size: size, color: accent, background: "#ffffff")
                : networkIcon(item.network, size: size, dark: dark)
            cells.append(anchor(item.url, icon(design, alt: item.network.title), color: accent))
        }
        let body = column
            ? cells.map { "<tr><td style=\"padding:3px 0\">\($0)</td></tr>" }.joined()
            : "<tr>" + cells.map { "<td style=\"padding:0 6px 0 0\">\($0)</td>" }.joined() + "</tr>"
        return "<table cellpadding=\"0\" cellspacing=\"0\" border=\"0\">\(body)</table>"
    }

    private mutating func banner(_ width: Int) -> String {
        let b = profile.banner
        guard b.enabled, !b.title.isEmpty else { return "" }
        let background = Self.color(b.background, or: recipe.layout == .campagne ? "#e9dfcc" : accent)
        let ink = Self.isLight(background) ? "#2b2619" : "#ffffff"
        var button = ""
        if !b.button.isEmpty {
            let fill = Self.isLight(background) ? "#2b2619" : "#ffffff"
            let label = Self.isLight(background) ? "#ffffff" : "#111111"
            button = "<td align=\"right\" valign=\"bottom\" style=\"padding:14px 16px\"><span style=\"display:inline-block;background:\(fill);border-radius:14px;padding:6px 14px;font-size:11px;font-weight:bold;color:\(label)\">\(anchor(b.url, Self.escape(b.button), color: label))</span></td>"
        }
        return "<table cellpadding=\"0\" cellspacing=\"0\" border=\"0\" width=\"\(width)\" style=\"background:\(background);border-radius:8px;margin-top:12px\"><tr>"
            + "<td style=\"padding:14px 16px\"><div style=\"font-family:Georgia,serif;font-size:18px;color:\(ink)\">\(anchor(b.url, Self.escape(b.title), color: ink))</div>"
            + "<div style=\"font-size:11px;color:\(ink);margin-top:2px\">\(Self.escape(b.subtitle))</div></td>\(button)</tr></table>"
    }

    static func isLight(_ hex: String) -> Bool {
        guard let v = Int(hex.dropFirst(), radix: 16) else { return false }
        return 0.299 * Double((v >> 16) & 0xFF) + 0.587 * Double((v >> 8) & 0xFF) + 0.114 * Double(v & 0xFF) > 160
    }

    private func line(_ text: String, size: Double, color: String, style: String = "") -> String {
        text.isEmpty ? "" : "<div style=\"font-size:\(size)px;color:\(color);\(style)\">\(Self.escape(text))</div>"
    }

    private func caps(_ text: String, color: String) -> String {
        line(text, size: 10, color: color, style: "letter-spacing:1.3px;text-transform:uppercase;font-weight:bold")
    }

    private func table(_ cells: String, width: Int? = nil, style: String = "") -> String {
        "<table cellpadding=\"0\" cellspacing=\"0\" border=\"0\"\(width.map { " width=\"\($0)\"" } ?? "") style=\"\(style)\"><tr>\(cells)</tr></table>"
    }

    private func cell(_ inner: String, _ style: String = "vertical-align:middle") -> String {
        inner.isEmpty ? "" : "<td style=\"\(style)\">\(inner)</td>"
    }

    private var role: String { [profile.jobTitle, profile.company].filter { !$0.isEmpty }.joined(separator: " · ") }

    private func wrap(_ inner: String, style: String = "") -> String {
        var legal = ""
        if !profile.legal.isEmpty, recipe.layout != .compact {
            legal = line(profile.legal, size: 9.5, color: "#999999", style: "margin-top:7px;line-height:1.4;max-width:440px")
        }
        return "<div style=\"font-family:Helvetica,Arial,sans-serif;line-height:1.4;color:#222222;\(style)\">\(inner)</div>\(legal)"
    }

    // MARK: Les dix dispositions

    private mutating func body() -> String {
        let p = profile
        let e = Self.escape
        let name = { (size: Double, color: String, font: String) in "<div style=\"\(font)font-size:\(size)px;color:\(color)\">\(e(p.name))</div>" }
        switch recipe.layout {
        case .vitrine:
            let text = name(21, "#111111", titleFont) + line(role, size: 12.5, color: "#333333", style: "margin-bottom:6px") + infos(.plain)
            let top = cell(photo(84), "width:96px;vertical-align:middle") + cell(text) + cell(networks(26, column: true), "vertical-align:middle;padding-left:14px")
            return wrap(table(top, width: 440) + banner(440))
        case .aplat:
            let left = photo(78, ring: "#ffffff") + line(p.company, size: 13, color: "#ffffff", style: "\(titleFont)margin-top:8px")
            let right = name(18, "#111111", titleFont) + caps(p.jobTitle, color: accent) + "<div style=\"height:9px\"></div>" + infos(.square)
                + "<div style=\"margin-top:10px\">\(networks(22))</div>"
            let cells = "<td align=\"center\" width=\"134\" style=\"background:\(accent);padding:18px 12px;vertical-align:middle\">\(left)</td>" + cell(right, "padding:16px 18px;vertical-align:middle")
            return wrap(table(cells, width: 440, style: "border:1px solid #e3e3e3;border-radius:10px"))
        case .colonnes:
            let left = logo(62) + line(p.company, size: 12, color: "#111111", style: "\(titleFont)margin-top:7px;white-space:nowrap")
            let right = name(18, "#111111", titleFont) + line(p.jobTitle, size: 12, color: "#666666", style: "margin-bottom:8px") + infos(.disc)
                + "<div style=\"margin-top:10px\">\(networks(22))</div>"
            return wrap(table("<td align=\"center\" style=\"padding-right:20px;vertical-align:middle\">\(left)</td>" + cell(right, "border-left:2px solid \(accent);padding-left:20px;vertical-align:middle")))
        case .pied:
            let text = name(18, "#111111", titleFont) + line(p.jobTitle, size: 12, color: accent, style: "font-weight:bold") + "<div style=\"margin-top:6px\">\(infos(.plain))</div>"
            let top = cell(photo(76, shape: .rounded), "width:88px;vertical-align:middle") + cell(text) + "<td align=\"right\" style=\"vertical-align:middle\">\(logo(46))</td>"
            let site = anchor(p.website, e(p.website), color: "#ffffff")
            let bar = "<td style=\"padding:9px 14px;color:#ffffff;font-size:11.5px\">\(site)</td><td align=\"right\" style=\"padding:9px 14px\">\(networks(22, onAccent: true))</td>"
            return wrap(table(top, width: 440) + table(bar, width: 440, style: "background:\(accent);border-radius:8px;margin-top:12px"))
        case .carte:
            let head = "<td align=\"right\" height=\"54\" style=\"background:\(accent);padding:0 14px;color:#ffffff;font-size:15px;\(titleFont)\">\(e(p.company))</td>"
            let identity = name(18, "#111111", titleFont) + line(p.jobTitle, size: 12, color: "#666666")
            let middle = table(cell(identity, "vertical-align:bottom") + "<td align=\"right\" style=\"vertical-align:bottom\">\(networks(24))</td>", width: 364, style: "margin-top:6px")
            let bottom = "<div style=\"border-top:1px solid #eeeeee;margin-top:10px;padding-top:8px\">\(infos(.plain))</div>"
            let content = "<div style=\"padding:10px 18px 14px\">\(photo(72, ring: "#ffffff"))\(middle)\(bottom)</div>"
            return wrap("<table cellpadding=\"0\" cellspacing=\"0\" border=\"0\" width=\"400\" style=\"border:1px solid #e3e3e3;border-radius:12px\"><tr>\(head)</tr><tr><td>\(content)</td></tr></table>")
        case .portrait:
            let text = name(24, "#111111", titleFont) + caps(role, color: accent)
                + "<div style=\"width:40px;height:2px;background:\(accent);margin:10px 0;font-size:0\">&nbsp;</div>" + infos(.hollow)
                + "<div style=\"margin-top:8px\">\(networks(23))</div>"
            return wrap(table(cell(photo(112, 146, shape: .portrait), "padding-right:20px;vertical-align:top") + cell(text, "vertical-align:top;padding-top:2px")))
        case .nuit:
            let text = name(18, "#ffffff", titleFont) + caps(p.jobTitle, color: second)
                + "<div style=\"margin-top:8px\">\(infos(.plain, glyphColor: second, textColor: "#dfe2e8"))</div>"
            let cells = cell(photo(78, ring: second), "width:78px;vertical-align:middle;padding:18px 16px 18px 20px") + cell(text)
                + cell(networks(26, column: true, dark: true), "vertical-align:middle;padding:0 20px 0 14px")
            return wrap(table(cells, width: 440, style: "background:#14171d;border-radius:12px"))
        case .manuscrite:
            let paraph = "<div style=\"font-family:'Snell Roundhand','Apple Chancery',cursive;font-size:34px;color:\(accent);line-height:1.1\">\(e(p.name))</div>"
            let inline = inlineContacts()
            let text = line([p.jobTitle, p.company].filter { !$0.isEmpty }.joined(separator: ", "), size: 13, color: "#111111", style: "font-weight:bold") + inline
            let row = table(cell(photo(52), "padding-right:14px;vertical-align:middle") + cell(text))
            return wrap(paraph + "<div style=\"border-top:1px solid #dddddd;padding-top:11px;margin-top:6px\">\(row)</div>")
        case .campagne:
            let text = line(p.name, size: 15, color: "#111111", style: titleFont)
                + line([p.jobTitle, p.mobile.isEmpty ? p.phone : p.mobile].filter { !$0.isEmpty }.joined(separator: " · "), size: 11.5, color: "#666666")
            let top = cell(logo(40), "padding-right:12px;vertical-align:middle") + cell(text) + "<td align=\"right\" style=\"vertical-align:middle\">\(networks(24))</td>"
            return wrap(table(top, width: 440) + banner(440))
        case .compact:
            let head = "<div><b style=\"font-size:13.5px;color:#111111\">\(e(p.name))</b><span style=\"font-size:12px;color:#666666\"> &nbsp;\(e([p.jobTitle, p.company].filter { !$0.isEmpty }.joined(separator: ", ")))</span></div>"
            return wrap(head + inlineContacts(trailing: networks(18)), style: "border-left:3px solid \(accent);padding-left:12px")
        }
    }

    private mutating func inlineContacts(trailing: String = "") -> String {
        var cells = ""
        for item in contacts.filter({ $0.glyph == "mobile" || $0.glyph == "web" || ($0.glyph == "phone" && profile.mobile.isEmpty) }) {
            cells += cell(icon(SignatureIcon(glyph: item.glyph, size: 12, color: accent), alt: ""), "padding-right:5px;vertical-align:middle")
            cells += cell(anchor(item.url, Self.escape(item.value), color: "#444444"), "padding-right:14px;font-size:11.5px;color:#444444;vertical-align:middle;white-space:nowrap")
        }
        cells += cell(trailing)
        return table(cells, style: "margin-top:5px")
    }
}
