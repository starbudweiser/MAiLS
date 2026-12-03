import Foundation

/// Une image jointe au message (PNG, ou GIF animé), désignée dans le HTML par `cid:identifiant`.
public struct SignatureAttachment: Sendable, Equatable {
    public var contentID: String
    public var png: Data
    public init(contentID: String, png: Data) {
        self.contentID = contentID
        self.png = png
    }
    public var mimeType: String { png.starts(with: Array("GIF8".utf8)) ? "image/gif" : "image/png" }
}

public struct RenderedSignature: Sendable, Equatable {
    public var html: String
    public var text: String
    public var attachments: [SignatureAttachment]

    /// HTML autonome (images incorporées) pour l'aperçu et le presse-papiers.
    public var selfContainedHTML: String {
        attachments.reduce(html) { out, file in
            out.replacingOccurrences(of: "cid:\(file.contentID)\"", with: "data:\(file.mimeType);base64,\(file.png.base64EncodedString())\"")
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

    let profile: SignatureProfile
    let recipe: StyleRecipe
    let crop: PhotoCrop
    let assets: Assets
    /// Aperçu de l'éditeur : chaque élément devient un lien `mails-el:` qui ouvre ses réglages.
    var marks = false
    var selected: Element?
    private var files: [String: Data] = [:]

    public enum Element: String, Sendable { case photo, name, job, contact, colors }

    public static func render(_ content: MailSignature.Content, assets: Assets, marks: Bool = false, selected: Element? = nil) -> RenderedSignature {
        var renderer = SignatureRenderer(profile: content.profile, recipe: content.recipe, crop: content.crop, assets: assets)
        renderer.marks = marks
        renderer.selected = selected
        let html = renderer.body()
        let attachments = renderer.files.sorted { $0.key < $1.key }.map { SignatureAttachment(contentID: $0.key, png: $0.value) }
        return RenderedSignature(html: html, text: plainText(content.profile), attachments: attachments)
    }

    /// Fond de l'aperçu dans la fenêtre d'écriture : le papier d'une signature qui le peint, sinon blanc.
    public static func previewPaper(_ content: MailSignature.Content) -> String {
        let recipe = content.recipe
        guard recipe.layout.isDesign || recipe.layout == .nuit || recipe.paper != nil else { return "#ffffff" }
        return color(recipe.paper ?? recipe.layout.palette.paper, or: "#ffffff")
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

    static func escape(_ s: String) -> String {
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

    static func color(_ value: String, or fallback: String) -> String {
        value.range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) != nil ? value : fallback
    }

    var accent: String { Self.color(recipe.accent, or: "#12355b") }
    var second: String { Self.color(recipe.secondary, or: "#e0a43b") }
    var titleFont: String { recipe.serif ? "font-family:Georgia,'Times New Roman',serif;" : "font-weight:bold;" }

    /// Marge supplémentaire des cartouches.
    var air: Int { Int(max(0, min(24, recipe.cardPadding ?? 0)).rounded()) }

    var ink: String { Self.color(recipe.ink ?? recipe.layout.palette.ink, or: "#222222") }
    var paper: String { Self.color(recipe.paper ?? recipe.layout.palette.paper, or: "#ffffff") }
    /// La couleur de texte du modèle, sauf si l'utilisateur en a choisi une.
    func text(_ fallback: String) -> String { recipe.ink.map { Self.color($0, or: fallback) } ?? fallback }

    /// Dans l'aperçu, rend un élément cliquable et montre celui qui est choisi.
    func mark(_ element: Element, _ inner: String) -> String {
        guard marks, !inner.isEmpty else { return inner }
        let outline = selected == element ? "outline:2px solid #0a84ff;outline-offset:2px;" : ""
        return "<a href=\"mails-el:\(element.rawValue)\" style=\"display:block;text-decoration:none;color:inherit;cursor:pointer;\(outline)\">\(inner)</a>"
    }

    static func cssFamily(_ family: String) -> String {
        let generic = family == "Georgia" || family == "Times New Roman" ? "serif" : (family == "Courier New" ? "monospace" : "sans-serif")
        return "font-family:'\(family)',\(generic);"
    }

    /// Police qu'on peut écrire en vrai texte chez le destinataire ; les autres partent en image.
    static func isWeb(_ family: String) -> Bool { StyleRecipe.webFonts.contains(family) }

    /// Nom ou fonction : vrai texte avec une police courante, image avec une police du Mac.
    mutating func styled(_ value: String, element: Element, size: Double, color: String, family: String?, fallbackCSS: String,
                         weight: Int?, spacing: Double, uppercase: Bool, maxWidth: Int, style: String = "") -> String {
        guard !value.isEmpty else { return "" }
        if let family, !Self.isWeb(family) {
            guard let made = SignatureImages.text(value, family: family, size: size, weight: weight ?? 400, color: color,
                                                  spacing: spacing, uppercase: uppercase, maxWidth: maxWidth) else { return "" }
            let id = "t-\(element.rawValue)-\(abs(value.hashValue % 100_000))"
            return mark(element, "<div style=\"\(style)\">\(image(id, made.png, width: made.width, height: made.height, alt: value))</div>")
        }
        var css = family.map(Self.cssFamily) ?? fallbackCSS
        if let weight { css += "font-weight:\(weight);" }
        if spacing != 0 { css += "letter-spacing:\(String(format: "%.1f", spacing * size))px;" }
        if uppercase { css += "text-transform:uppercase;" }
        return mark(element, "<div style=\"\(css)font-size:\(String(format: "%g", (size * 10).rounded() / 10))px;color:\(color);line-height:1.2;\(style)\">\(Self.escape(value))</div>")
    }

    mutating func nameBlock(_ size: Double, _ color: String, css: String? = nil, family: String? = nil, spacing: Double = 0,
                            uppercase: Bool = false, maxWidth: Int = 300, value: String? = nil, style: String = "") -> String {
        styled(value ?? profile.name, element: .name, size: size * (recipe.nameScale ?? 1), color: color,
               family: recipe.nameFont ?? family, fallbackCSS: css ?? titleFont, weight: recipe.nameWeight,
               spacing: recipe.nameSpacing ?? spacing, uppercase: recipe.nameUppercase ?? uppercase, maxWidth: maxWidth, style: style)
    }

    mutating func jobBlock(_ size: Double, _ color: String, css: String = "", family: String? = nil, spacing: Double = 0,
                           uppercase: Bool = false, maxWidth: Int = 300, value: String? = nil, style: String = "") -> String {
        styled(value ?? profile.jobTitle, element: .job, size: size * (recipe.jobScale ?? 1), color: color,
               family: recipe.jobFont ?? family, fallbackCSS: css, weight: nil, spacing: spacing, uppercase: uppercase,
               maxWidth: maxWidth, style: style)
    }

    /// Le nom pour une écriture manuscrite : un mot tout en capitales y devient illisible, on ne garde que son initiale.
    var scriptName: String {
        guard recipe.nameFont == nil else { return profile.name }
        return profile.name.split(separator: " ", omittingEmptySubsequences: false).map { word in
            word.count > 1 && word == word.uppercased() ? String(word).capitalized : String(word)
        }.joined(separator: " ")
    }

    var contactCSS: String { recipe.contactFont.map(Self.cssFamily) ?? "" }
    func contactSize(_ base: Double) -> String { String(format: "%g", (base * (recipe.contactScale ?? 1) * 10).rounded() / 10) }

    func anchor(_ url: String, _ inner: String, color: String) -> String {
        let target = marks ? "" : Self.link(url)
        return target.isEmpty ? inner : "<a href=\"\(Self.escape(target))\" style=\"color:\(color);text-decoration:none\">\(inner)</a>"
    }

    mutating func image(_ id: String, _ data: Data?, width: Int, height: Int, alt: String = "") -> String {
        guard let data else { return "" }
        files[id] = data
        return "<img src=\"cid:\(id)\" width=\"\(width)\" height=\"\(height)\" alt=\"\(Self.escape(alt))\" style=\"display:block;border:0\">"
    }

    mutating func icon(_ icon: SignatureIcon, alt: String) -> String {
        image(icon.contentID, icon.png(), width: icon.size, height: icon.size, alt: alt)
    }

    /// Taille et données de la photo à la forme choisie ; le rapport est toujours respecté.
    func photoImage(_ base: Int, ring: String? = nil, monochrome: Bool = false) -> (png: Data, width: Int, height: Int)? {
        guard let source = assets.photo else { return nil }
        var framing = crop
        if ring != nil { framing.ring = true }
        if monochrome { framing.monochrome = true }
        let aspect = framing.shape.aspect
        let width = Int((Double(base) * (recipe.photoScale ?? 1) * max(1, aspect.squareRoot())).rounded())
        let height = Int((Double(width) / aspect).rounded())
        guard let data = SignatureImages.photo(source, crop: framing, width: width, height: height, ringColor: ring ?? accent) else { return nil }
        return (data, width, height)
    }

    mutating func photo(_ base: Int, ring: String? = nil, monochrome: Bool = false) -> String {
        guard let made = photoImage(base, ring: ring, monochrome: monochrome) else { return "" }
        return mark(.photo, image("photo-\(made.width)", made.png, width: made.width, height: made.height, alt: profile.name))
    }

    mutating func logo(_ side: Int) -> String {
        if let source = assets.logo, let made = SignatureImages.logo(source, maxSide: side) {
            return image("logo-\(side)", made.png, width: made.width, height: made.height, alt: profile.company)
        }
        guard !profile.company.isEmpty else { return "" }
        return image("logo-\(side)", SignatureImages.monogram(profile.company, side: side, color: accent), width: side, height: side, alt: profile.company)
    }

    enum ContactStyle { case plain, disc, square, hollow }

    var contacts: [(glyph: String, value: String, url: String)] {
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

    mutating func infos(_ style: ContactStyle, glyphColor: String? = nil, textColor: String = "#333333") -> String {
        let textColor = text(textColor)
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
            rows += "<td style=\"padding:2px 0;\(contactCSS)font-size:\(contactSize(11.5))px;color:\(textColor);white-space:nowrap;vertical-align:middle\">\(anchor(item.url, Self.escape(item.value), color: textColor))</td></tr>"
        }
        return mark(.contact, "<table cellpadding=\"0\" cellspacing=\"0\" border=\"0\">\(rows)</table>")
    }

    func networkIcon(_ network: SocialNetwork, size: Int, dark: Bool) -> SignatureIcon {
        if dark { return SignatureIcon(glyph: network.rawValue, size: size, color: "#ffffff", background: "#262b34") }
        return switch recipe.iconStyle {
        case .round: SignatureIcon(glyph: network.rawValue, size: size, color: "#ffffff", background: accent)
        case .rounded: SignatureIcon(glyph: network.rawValue, size: size, color: "#ffffff", background: accent, radius: 6)
        case .outline: SignatureIcon(glyph: network.rawValue, size: size, color: accent, background: "#ffffff", border: accent)
        case .brand: SignatureIcon(glyph: network.rawValue, size: size, color: "#ffffff", background: network.brandColor)
        case .glyph: SignatureIcon(glyph: network.rawValue, size: size - 6, color: accent)
        }
    }

    mutating func networks(_ size: Int, column: Bool = false, dark: Bool = false, onAccent: Bool = false) -> String {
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

    mutating func banner(_ width: Int) -> String {
        let b = profile.banner
        guard b.enabled, !b.title.isEmpty else { return "" }
        let background = Self.color(b.background, or: recipe.layout == .campagne ? "#e9dfcc" : accent)
        let ink = Self.isLight(background) ? "#2b2619" : "#ffffff"
        var button = ""
        if !b.button.isEmpty {
            let fill = Self.isLight(background) ? "#2b2619" : "#ffffff"
            let label = Self.isLight(background) ? "#ffffff" : "#111111"
            button = "<td align=\"right\" valign=\"bottom\" style=\"padding:\(14 + air)px 16px\"><span style=\"display:inline-block;background:\(fill);border-radius:14px;padding:6px 14px;font-size:11px;font-weight:bold;color:\(label)\">\(anchor(b.url, Self.escape(b.button), color: label))</span></td>"
        }
        return "<table cellpadding=\"0\" cellspacing=\"0\" border=\"0\" width=\"\(width)\" style=\"background:\(background);border-radius:8px;margin-top:12px\"><tr>"
            + "<td style=\"padding:\(14 + air)px 16px\"><div style=\"font-family:Georgia,serif;font-size:18px;color:\(ink)\">\(anchor(b.url, Self.escape(b.title), color: ink))</div>"
            + "<div style=\"font-size:11px;color:\(ink);margin-top:2px\">\(Self.escape(b.subtitle))</div></td>\(button)</tr></table>"
    }

    static func isLight(_ hex: String) -> Bool {
        guard let v = Int(hex.dropFirst(), radix: 16) else { return false }
        return 0.299 * Double((v >> 16) & 0xFF) + 0.587 * Double((v >> 8) & 0xFF) + 0.114 * Double(v & 0xFF) > 160
    }

    func line(_ text: String, size: Double, color: String, style: String = "") -> String {
        text.isEmpty ? "" : "<div style=\"font-size:\(size)px;color:\(color);\(style)\">\(Self.escape(text))</div>"
    }

    mutating func capsJob(_ value: String, color: String) -> String {
        jobBlock(10, color, css: "font-weight:bold;", spacing: 0.13, uppercase: true, value: value)
    }

    func caps(_ text: String, color: String) -> String {
        line(text, size: 10, color: color, style: "letter-spacing:1.3px;text-transform:uppercase;font-weight:bold")
    }

    func table(_ cells: String, width: Int? = nil, style: String = "") -> String {
        "<table cellpadding=\"0\" cellspacing=\"0\" border=\"0\"\(width.map { " width=\"\($0)\"" } ?? "") style=\"\(style)\"><tr>\(cells)</tr></table>"
    }

    func cell(_ inner: String, _ style: String = "vertical-align:middle") -> String {
        inner.isEmpty ? "" : "<td style=\"\(style)\">\(inner)</td>"
    }

    var role: String { [profile.jobTitle, profile.company].filter { !$0.isEmpty }.joined(separator: " · ") }

    func wrap(_ inner: String, style: String = "") -> String {
        var legal = ""
        if !profile.legal.isEmpty, recipe.layout != .compact {
            legal = line(profile.legal, size: 9.5, color: "#999999", style: "margin-top:7px;line-height:1.4;max-width:440px")
        }
        // Un fond choisi par l'utilisateur s'ajoute aux modèles classiques qui n'en dessinent pas.
        let ground = !recipe.layout.isDesign && recipe.layout != .nuit && recipe.paper != nil ? "background:\(paper);padding:12px;display:inline-block;" : ""
        return "<div style=\"font-family:Helvetica,Arial,sans-serif;line-height:1.4;color:\(text("#222222"));\(ground)\(style)\">\(inner)</div>\(legal)"
    }

    // MARK: Les dix dispositions

    mutating func body() -> String {
        let p = profile
        let e = Self.escape
        switch recipe.layout {
        case .vitrine:
            let text = nameBlock(21, self.text("#111111")) + jobBlock(12.5, self.text("#333333"), value: role, style: "margin-bottom:6px") + infos(.plain)
            let top = cell(photo(84), "width:96px;vertical-align:middle") + cell(text) + cell(networks(26, column: true), "vertical-align:middle;padding-left:14px")
            return wrap(table(top, width: 440) + banner(440))
        case .aplat:
            let left = photo(78, ring: "#ffffff") + line(p.company, size: 13, color: "#ffffff", style: "\(titleFont)margin-top:8px")
            let right = nameBlock(18, text("#111111")) + capsJob(p.jobTitle, color: accent) + "<div style=\"height:9px\"></div>" + infos(.square)
                + "<div style=\"margin-top:10px\">\(networks(22))</div>"
            let cells = "<td align=\"center\" width=\"134\" style=\"background:\(accent);padding:\(18 + air)px 12px;vertical-align:middle\">\(left)</td>" + cell(right, "padding:\(16 + air)px 18px;vertical-align:middle")
            return wrap(table(cells, width: 440, style: "border:1px solid #e3e3e3;border-radius:10px"))
        case .colonnes:
            let left = logo(62) + line(p.company, size: 12, color: "#111111", style: "\(titleFont)margin-top:7px;white-space:nowrap")
            let right = nameBlock(18, text("#111111")) + jobBlock(12, text("#666666"), style: "margin-bottom:8px") + infos(.disc)
                + "<div style=\"margin-top:10px\">\(networks(22))</div>"
            return wrap(table("<td align=\"center\" style=\"padding-right:20px;vertical-align:middle\">\(left)</td>" + cell(right, "border-left:2px solid \(accent);padding-left:20px;vertical-align:middle")))
        case .pied:
            let identity = nameBlock(18, self.text("#111111")) + jobBlock(12, accent, css: "font-weight:bold;") + "<div style=\"margin-top:6px\">\(infos(.plain))</div>"
            let top = cell(photo(76), "width:88px;vertical-align:middle") + cell(identity) + "<td align=\"right\" style=\"vertical-align:middle\">\(logo(46))</td>"
            let site = anchor(p.website, e(p.website), color: "#ffffff")
            let bar = "<td style=\"padding:\(9 + air)px 14px;color:#ffffff;font-size:11.5px\">\(site)</td><td align=\"right\" style=\"padding:\(9 + air)px 14px\">\(networks(22, onAccent: true))</td>"
            return wrap(table(top, width: 440) + table(bar, width: 440, style: "background:\(accent);border-radius:8px;margin-top:12px"))
        case .carte:
            let head = "<td align=\"right\" height=\"\(54 + air * 2)\" style=\"background:\(accent);padding:0 14px;color:#ffffff;font-size:15px;\(titleFont)\">\(e(p.company))</td>"
            let identity = nameBlock(18, text("#111111")) + jobBlock(12, text("#666666"))
            let middle = table(cell(identity, "vertical-align:bottom") + "<td align=\"right\" style=\"vertical-align:bottom\">\(networks(24))</td>", width: 364, style: "margin-top:6px")
            let bottom = "<div style=\"border-top:1px solid #eeeeee;margin-top:10px;padding-top:8px\">\(infos(.plain))</div>"
            let content = "<div style=\"padding:\(10 + air)px 18px \(14 + air)px\">\(photo(72, ring: "#ffffff"))\(middle)\(bottom)</div>"
            return wrap("<table cellpadding=\"0\" cellspacing=\"0\" border=\"0\" width=\"400\" style=\"border:1px solid #e3e3e3;border-radius:12px\"><tr>\(head)</tr><tr><td>\(content)</td></tr></table>")
        case .portrait:
            let identity = nameBlock(24, self.text("#111111")) + capsJob(role, color: accent)
                + "<div style=\"width:40px;height:2px;background:\(accent);margin:10px 0;font-size:0\">&nbsp;</div>" + infos(.hollow)
                + "<div style=\"margin-top:8px\">\(networks(23))</div>"
            return wrap(table(cell(photo(112), "padding-right:20px;vertical-align:top") + cell(identity, "vertical-align:top;padding-top:2px")))
        case .nuit:
            let identity = nameBlock(18, self.text("#ffffff")) + capsJob(p.jobTitle, color: recipe.shownAccent)
                + "<div style=\"margin-top:8px\">\(infos(.plain, glyphColor: recipe.shownAccent, textColor: "#dfe2e8"))</div>"
            let cells = cell(photo(78, ring: recipe.shownAccent), "width:78px;vertical-align:middle;padding:\(18 + air)px 16px \(18 + air)px 20px") + cell(identity, "vertical-align:middle;padding:\(14 + air)px 0")
                + cell(networks(26, column: true, dark: true), "vertical-align:middle;padding:\(14 + air)px 20px \(14 + air)px 14px")
            return wrap(table(cells, width: 440, style: "background:\(paper);border-radius:12px"))
        case .manuscrite:
            let paraph = nameBlock(40, accent, family: "SignPainter", maxWidth: 420, value: scriptName)
            let inline = inlineContacts()
            let identity = jobBlock(13, self.text("#111111"), css: "font-weight:bold;", value: [p.jobTitle, p.company].filter { !$0.isEmpty }.joined(separator: ", ")) + inline
            let row = table(cell(photo(52), "padding-right:14px;vertical-align:middle") + cell(identity))
            return wrap(paraph + "<div style=\"border-top:1px solid #dddddd;padding-top:11px;margin-top:6px\">\(row)</div>")
        case .campagne:
            let identity = nameBlock(15, self.text("#111111"))
                + jobBlock(11.5, self.text("#666666"), value: [p.jobTitle, p.mobile.isEmpty ? p.phone : p.mobile].filter { !$0.isEmpty }.joined(separator: " · "))
            let top = cell(logo(40), "padding-right:12px;vertical-align:middle") + cell(identity) + "<td align=\"right\" style=\"vertical-align:middle\">\(networks(24))</td>"
            return wrap(table(top, width: 440) + banner(440))
        case .compact:
            let head = nameBlock(13.5, text("#111111"), css: "font-weight:bold;") + jobBlock(12, text("#666666"), value: [p.jobTitle, p.company].filter { !$0.isEmpty }.joined(separator: ", "))
            return wrap(head + inlineContacts(trailing: networks(18)), style: "border-left:3px solid \(accent);padding-left:12px")
        default:
            return extraBody()
        }
    }

    mutating func inlineContacts(trailing: String = "") -> String {
        var cells = ""
        for item in contacts.filter({ $0.glyph == "mobile" || $0.glyph == "web" || ($0.glyph == "phone" && profile.mobile.isEmpty) }) {
            cells += cell(icon(SignatureIcon(glyph: item.glyph, size: 12, color: accent), alt: ""), "padding-right:5px;vertical-align:middle")
            cells += cell(anchor(item.url, Self.escape(item.value), color: text("#444444")), "padding-right:14px;\(contactCSS)font-size:\(contactSize(11.5))px;color:\(text("#444444"));vertical-align:middle;white-space:nowrap")
        }
        let details = mark(.contact, table(cells))
        return table(cell(details) + cell(trailing), style: "margin-top:5px")
    }
}
