import Foundation

/// Une image placée dans le texte : elle part dans le message (`cid:`), pas comme pièce jointe. L'alignement est celui du paragraphe.
public struct RichImage: Sendable, Equatable, Codable {
    /// Content-ID de la pièce jointe qui porte l'image.
    public var id: String
    public var name: String
    /// Largeur en pour cent de celle du texte (25 à 100).
    public var width: Int

    public init(id: String, name: String, width: Int = 50) {
        self.id = id
        self.name = name
        self.width = min(max(width, 25), 100)
    }

    /// Caractère qui tient la place de l'image dans le texte.
    public static let placeholder = "\u{FFFC}"
    /// Largeur du texte d'un message, en pixels, sur laquelle le pourcentage s'applique.
    public static let referenceWidth = 600
}

/// Un morceau de texte et sa mise en forme. `nil` : la valeur par défaut du message.
public struct RichRun: Sendable, Equatable, Codable {
    public var text: String
    public var bold = false
    public var italic = false
    public var underline = false
    public var strike = false
    /// Couleur « #rrggbb ».
    public var color: String?
    public var font: String?
    public var size: Double?
    public var link: String?
    /// Cette partie est une image (le texte est alors `RichImage.placeholder`).
    public var image: RichImage?

    public init(_ text: String, bold: Bool = false, italic: Bool = false, underline: Bool = false, strike: Bool = false,
                color: String? = nil, font: String? = nil, size: Double? = nil, link: String? = nil, image: RichImage? = nil) {
        self.text = text
        self.bold = bold
        self.italic = italic
        self.underline = underline
        self.strike = strike
        self.color = color
        self.font = font
        self.size = size
        self.link = link
        self.image = image
    }

    func sameStyle(as other: RichRun) -> Bool {
        var a = self, b = other
        a.text = ""; b.text = ""
        return a == b
    }
}

/// Un paragraphe du message (maquette `maquettes/mise_en_page.html`).
public struct RichParagraph: Sendable, Equatable, Codable {
    public enum Kind: String, Sendable, Codable, CaseIterable { case paragraph, title, subtitle, small, bullet, numbered, quote }
    public enum Align: String, Sendable, Codable { case left, center, right }

    public var kind: Kind
    public var align: Align
    /// Retrait, en crans de 24 points.
    public var indent: Int
    public var runs: [RichRun]

    public init(_ kind: Kind = .paragraph, align: Align = .left, indent: Int = 0, runs: [RichRun] = []) {
        self.kind = kind
        self.align = align
        self.indent = indent
        self.runs = runs
    }

    public var text: String { runs.map(\.text).joined() }
    var isList: Bool { kind == .bullet || kind == .numbered }
}

public enum RichText {
    /// Police de base des messages envoyés.
    public static let baseFont = "-apple-system,Helvetica,Arial,sans-serif"

    // MARK: HTML

    /// Fragment HTML aux styles en ligne (lus par toutes les messageries), enveloppé dans la police et la taille de base.
    public static func html(_ paragraphs: [RichParagraph], font: String? = nil, size: Double = 14) -> String {
        var out = "<div style=\"font-family:\(css(font.map(fontStack) ?? baseFont));font-size:\(number(size))px;line-height:1.45\">"
        var index = 0
        while index < paragraphs.count {
            let paragraph = paragraphs[index]
            if paragraph.isList {
                let tag = paragraph.kind == .bullet ? "ul" : "ol"
                out += "<\(tag) style=\"margin:0 0 0 \(paragraph.indent * 24)px;padding-left:24px\">"
                while index < paragraphs.count, paragraphs[index].kind == paragraph.kind, paragraphs[index].indent == paragraph.indent {
                    out += "<li\(alignStyle(paragraphs[index].align))>\(runsHTML(paragraphs[index].runs))</li>"
                    index += 1
                }
                out += "</\(tag)>"
                continue
            }
            out += block(paragraph)
            index += 1
        }
        return out + "</div>"
    }

    private static func block(_ p: RichParagraph) -> String {
        let content = p.runs.allSatisfy({ $0.text.isEmpty }) ? "<br>" : runsHTML(p.runs)
        let margin = p.indent > 0 ? "margin-left:\(p.indent * 24)px;" : ""
        let align = p.align == .left ? "" : "text-align:\(p.align.rawValue);"
        switch p.kind {
        case .title: return "<h2 style=\"font-size:20px;font-weight:700;margin:10px 0 4px;\(margin)\(align)\">\(content)</h2>"
        case .subtitle: return "<h3 style=\"font-size:16px;font-weight:700;margin:8px 0 2px;\(margin)\(align)\">\(content)</h3>"
        case .small: return "<p style=\"font-size:12px;margin:0;\(margin)\(align)\">\(content)</p>"
        case .quote: return "<blockquote style=\"margin:4px 0 4px \(p.indent * 24)px;padding-left:10px;border-left:3px solid #c8c8c8;color:#555555;\(align)\">\(content)</blockquote>"
        default: return "<p style=\"margin:0;\(margin)\(align)\">\(content)</p>"
        }
    }

    private static func alignStyle(_ align: RichParagraph.Align) -> String {
        align == .left ? "" : " style=\"text-align:\(align.rawValue)\""
    }

    private static func imageHTML(_ image: RichImage) -> String {
        let pixels = RichImage.referenceWidth * image.width / 100
        return "<img src=\"cid:\(escape(image.id))\" alt=\"\(escape(image.name))\" width=\"\(pixels)\" "
            + "style=\"width:\(pixels)px;max-width:100%;height:auto;border:0;display:inline-block\">"
    }

    private static func runsHTML(_ runs: [RichRun]) -> String {
        merged(runs).map { run in
            if let image = run.image { return imageHTML(image) }
            var html = escape(run.text)
            var style = ""
            if let color = run.color, isHex(color) { style += "color:\(color);" }
            if let font = run.font { style += "font-family:\(css(fontStack(font)));" }
            if let size = run.size, size > 0 { style += "font-size:\(number(size))px;" }
            if !style.isEmpty { html = "<span style=\"\(style)\">\(html)</span>" }
            if run.strike { html = "<s>\(html)</s>" }
            if run.underline { html = "<u>\(html)</u>" }
            if run.italic { html = "<i>\(html)</i>" }
            if run.bold { html = "<b>\(html)</b>" }
            if let link = run.link, let safe = safeLink(link) { html = "<a href=\"\(escape(safe))\">\(html)</a>" }
            return html
        }.joined()
    }

    /// Les morceaux voisins de même style ne forment qu'une balise.
    static func merged(_ runs: [RichRun]) -> [RichRun] {
        var out: [RichRun] = []
        for run in runs where !run.text.isEmpty {
            if let last = out.last, last.sameStyle(as: run) { out[out.count - 1].text += run.text } else { out.append(run) }
        }
        return out
    }

    /// Seuls les liens web et les adresses e-mail partent ; le reste (javascript:, file:…) est retiré.
    public static func safeLink(_ link: String) -> String? {
        let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        if lower.hasPrefix("https://") || lower.hasPrefix("http://") || lower.hasPrefix("mailto:") { return trimmed }
        if !lower.contains(":"), trimmed.contains(".") { return trimmed.contains("@") ? "mailto:\(trimmed)" : "https://\(trimmed)" }
        return nil
    }

    private static func fontStack(_ family: String) -> String {
        switch family {
        case "Georgia", "Times New Roman": "'\(family)',serif"
        case "Courier New": "'Courier New',monospace"
        case "Helvetica": "Helvetica,Arial,sans-serif"
        case "Verdana": "Verdana,sans-serif"
        default: baseFont
        }
    }

    private static func isHex(_ s: String) -> Bool { s.range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) != nil }
    private static func css(_ s: String) -> String { s.replacingOccurrences(of: "\"", with: "'") }
    private static func number(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(v) }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    // MARK: Texte

    /// Version texte : puces et numéros écrits, citations précédées de « > ».
    public static func plain(_ paragraphs: [RichParagraph]) -> String {
        var number = 0
        var lines: [String] = []
        for p in paragraphs {
            let pad = String(repeating: "  ", count: p.indent)
            number = p.kind == .numbered ? number + 1 : 0
            switch p.kind {
            case .bullet: lines.append(pad + "• " + p.text)
            case .numbered: lines.append(pad + "\(number). " + p.text)
            case .quote: lines.append("> " + p.text)
            default: lines.append(pad + p.text)
            }
        }
        return lines.joined(separator: "\n").replacingOccurrences(of: RichImage.placeholder, with: "[image]")
    }

    // MARK: Mise en page automatique

    /// Genre proposé pour chaque ligne d'un texte brut. Les mots ne changent pas : seuls les repères de liste « - », « • », « 1. »
    /// sont retirés, puisque la liste les redessine.
    public static func autoKinds(_ text: String) -> [RichParagraph] {
        let lines = text.components(separatedBy: "\n")
        var out: [RichParagraph] = []
        for (i, raw) in lines.enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                if out.last.map({ !$0.text.isEmpty }) ?? false { out.append(RichParagraph()) }
                continue
            }
            let next = lines[(i + 1)...].first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }?.trimmingCharacters(in: .whitespaces)
            let previousEmpty = i == 0 || lines[i - 1].trimmingCharacters(in: .whitespaces).isEmpty
            if let rest = bulletContent(line) {
                out.append(RichParagraph(.bullet, runs: [RichRun(rest)]))
            } else if let rest = numberedContent(line) {
                if numberedIsHeading(lines, at: i) {
                    out.append(RichParagraph(.subtitle, runs: [RichRun(line)]))
                } else {
                    out.append(RichParagraph(.numbered, runs: [RichRun(rest)]))
                }
            } else if line.hasPrefix(">") {
                out.append(RichParagraph(.quote, runs: [RichRun(String(line.dropFirst()).trimmingCharacters(in: .whitespaces))]))
            } else if previousEmpty, i > 0, isHeadingLike(line), next != nil {
                out.append(RichParagraph(.subtitle, runs: [RichRun(line)]))
            } else {
                out.append(RichParagraph(runs: [RichRun(raw)]))
            }
        }
        while out.last?.text.isEmpty == true { out.removeLast() }
        return out
    }

    /// « 1. Vos fils à broder » suivi d'un paragraphe est un titre de section, pas un élément de liste : une ligne courte, sans
    /// ponctuation finale, dont la ligne suivante n'est pas un autre élément de liste. Décidé ici, jamais par le modèle.
    public static func numberedIsHeading(_ lines: [String], at index: Int) -> Bool {
        guard lines.indices.contains(index) else { return false }
        let line = lines[index].trimmingCharacters(in: .whitespaces)
        guard numberedContent(line) != nil, isHeadingLike(line) else { return false }
        guard let next = lines[(index + 1)...].first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })?
            .trimmingCharacters(in: .whitespaces) else { return false }
        return bulletContent(next) == nil && numberedContent(next) == nil
    }

    public static func bulletContent(_ line: String) -> String? {
        for marker in ["- ", "* ", "• ", "– "] where line.hasPrefix(marker) {
            return String(line.dropFirst(marker.count)).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    public static func numberedContent(_ line: String) -> String? {
        guard let match = line.range(of: "^[0-9]{1,2}[.)] +", options: .regularExpression) else { return nil }
        return String(line[match.upperBound...])
    }

    /// Ligne courte, sans ponctuation finale de phrase.
    static func isHeadingLike(_ line: String) -> Bool {
        guard line.count <= 70, let last = line.last else { return false }
        return !".,;:!?…".contains(last)
    }

    /// Met en gras ces expressions là où elles se trouvent dans le paragraphe (proposées par le modèle, vérifiées ici).
    public static func emphasize(_ phrases: [String], in paragraph: RichParagraph) -> RichParagraph {
        var p = paragraph
        let text = p.text
        var marks: [Range<String.Index>] = []
        for phrase in phrases where phrase.count >= 3 && phrase.count < text.count {
            if let range = text.range(of: phrase), !marks.contains(where: { $0.overlaps(range) }) { marks.append(range) }
        }
        guard !marks.isEmpty else { return p }
        marks.sort { $0.lowerBound < $1.lowerBound }
        let base = p.runs.first ?? RichRun("")
        var runs: [RichRun] = []
        var cursor = text.startIndex
        for range in marks {
            if cursor < range.lowerBound { var r = base; r.text = String(text[cursor..<range.lowerBound]); runs.append(r) }
            var bold = base
            bold.text = String(text[range])
            bold.bold = true
            runs.append(bold)
            cursor = range.upperBound
        }
        if cursor < text.endIndex { var r = base; r.text = String(text[cursor...]); runs.append(r) }
        p.runs = runs
        return p
    }
}
