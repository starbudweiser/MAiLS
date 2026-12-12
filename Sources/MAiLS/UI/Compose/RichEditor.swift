import AppKit
import MAiLSCore
import Observation
import SwiftUI

/// Repères de mise en page posés dans le texte : genre et retrait du paragraphe, couleur choisie, puce dessinée.
extension NSAttributedString.Key {
    static let mailsKind = NSAttributedString.Key("mails.kind")
    static let mailsIndent = NSAttributedString.Key("mails.indent")
    static let mailsColor = NSAttributedString.Key("mails.color")
    static let mailsMarker = NSAttributedString.Key("mails.marker")
}

/// Image placée dans le texte (maquette `maquettes/apercu_destinataire.html`) : une pièce jointe (`info.id`) affichée à `info.width` %
/// de la largeur de la ligne. Son alignement est celui de son paragraphe.
final class InlineImageAttachment: NSTextAttachment {
    let info: RichImage

    init(info: RichImage, image: NSImage) {
        self.info = info
        super.init(data: nil, ofType: nil)
        self.image = image
    }

    required init?(coder: NSCoder) { nil }

    private func bounds(lineWidth: CGFloat) -> CGRect {
        guard let image, image.size.width > 0 else { return .zero }
        let width = max(lineWidth - 8, 40) * CGFloat(info.width) / 100
        return CGRect(x: 0, y: 0, width: width, height: width * image.size.height / image.size.width)
    }

    override func attachmentBounds(for textContainer: NSTextContainer?, proposedLineFragment lineFrag: CGRect, glyphPosition position: CGPoint,
                                   characterIndex charIndex: Int) -> CGRect {
        bounds(lineWidth: lineFrag.width)
    }

    override func attachmentBounds(for attributes: [NSAttributedString.Key: Any], location: any NSTextLocation, textContainer: NSTextContainer?,
                                   proposedLineFragment: CGRect, position: CGPoint) -> CGRect {
        bounds(lineWidth: proposedLineFragment.width)
    }
}

/// Les images du brouillon, par Content-ID, pour redessiner le texte (reprise, mise à jour de la mise en page).
@MainActor
enum RichImages {
    static var cache: [String: NSImage] = [:]

    static func fill(from files: [OutgoingAttachment]) {
        for file in files {
            guard let id = file.contentID, cache[id] == nil, let image = NSImage(data: file.data) else { continue }
            cache[id] = image
        }
    }

    /// Une image trop grande est réduite avant de partir : 1 600 px de large suffisent pour un texte de 600 px, même sur un écran Retina.
    /// Un format que les messageries n'affichent pas toujours (HEIC, TIFF…) devient PNG.
    static func webSafe(_ file: OutgoingAttachment, maxWidth: CGFloat = 1600) -> OutgoingAttachment? {
        guard let rep = NSBitmapImageRep(data: file.data) else { return nil }
        let safe = ["image/png", "image/jpeg", "image/gif"].contains(file.mimeType)
        let tooBig = CGFloat(rep.pixelsWide) > maxWidth
        if safe, !tooBig { return file }
        if file.mimeType == "image/gif" { return file }
        var target = rep
        if tooBig, let image = NSImage(data: file.data) {
            let scale = maxWidth / CGFloat(rep.pixelsWide)
            let size = NSSize(width: maxWidth, height: (CGFloat(rep.pixelsHigh) * scale).rounded())
            let small = NSImage(size: size)
            small.lockFocus()
            image.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .copy, fraction: 1)
            small.unlockFocus()
            guard let tiff = small.tiffRepresentation, let resized = NSBitmapImageRep(data: tiff) else { return nil }
            target = resized
        }
        let jpeg = file.mimeType == "image/jpeg" || (!target.hasAlpha && file.mimeType != "image/png")
        let data = jpeg ? target.representation(using: .jpeg, properties: [.compressionFactor: 0.85])
                        : target.representation(using: .png, properties: [:])
        guard let data else { return nil }
        let name = (file.filename as NSString).deletingPathExtension + (jpeg ? ".jpg" : ".png")
        return OutgoingAttachment(filename: name, mimeType: jpeg ? "image/jpeg" : "image/png", data: data, contentID: file.contentID)
    }
}

/// Police et taille des nouveaux messages (Réglages › Envoi).
enum ComposeDefaults {
    static let fonts = ["system", "Helvetica", "Georgia", "Times New Roman", "Verdana", "Courier New"]
    static let sizes: [Double] = [10, 11, 12, 13, 14, 16, 18, 20, 24]
    static var font: String {
        get { UserDefaults.standard.string(forKey: "compose.font") ?? "system" }
        set { UserDefaults.standard.set(newValue, forKey: "compose.font") }
    }
    static var size: Double {
        get { (UserDefaults.standard.object(forKey: "compose.size") as? Double) ?? 14 }
        set { UserDefaults.standard.set(newValue, forKey: "compose.size") }
    }
    static var floatingBar: Bool {
        get { UserDefaults.standard.bool(forKey: "compose.floatingBar") }
        set { UserDefaults.standard.set(newValue, forKey: "compose.floatingBar") }
    }
    static func label(_ font: String) -> String { font == "system" ? L("format.font.system") : font }
    /// Présentation du message cité dans une réponse (maquette `maquettes/citation.html`) ; carte repliée par défaut.
    static var quoteStyle: QuoteStyle {
        get { UserDefaults.standard.string(forKey: "compose.quoteStyle").flatMap(QuoteStyle.init) ?? .folded }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "compose.quoteStyle") }
    }
}

/// A : carte repliée, B : citation en relief, C : extraits seulement.
enum QuoteStyle: String, CaseIterable {
    case folded, shown, excerpts
}

/// Couleurs du texte : lisibles sur le fond blanc du destinataire comme sur le panneau sombre.
enum TextColors {
    static let all: [(key: String, hex: String?)] = [("default", nil), ("gray", "#6e6e78"), ("red", "#c94f4a"), ("orange", "#c77a1c"),
                                                     ("green", "#3a8a4f"), ("blue", "#3b72c4"), ("purple", "#8159bd")]
}

/// État de la mise en forme sous le curseur, lu par les barres.
@MainActor
@Observable
final class FormatState {
    var bold = false
    var italic = false
    var underline = false
    var strike = false
    var kind = RichParagraph.Kind.paragraph
    var align = RichParagraph.Align.left
    var font = "system"
    var size = 14.0
    var color: String?
    var hasSelection = false
    /// « Mise en page appliquée » : bandeau sous le texte avec « Annuler ».
    var autoNotice = false
    var autoWorking = false
    /// ⌘K : la barre ouvre la saisie du lien.
    var linkRequest = 0
    @ObservationIgnored weak var editor: RichTextView?
}

// MARK: Conversion texte AppKit ↔ paragraphes

@MainActor
enum RichConvert {
    static func baseFont(_ family: String, size: Double, bold: Bool = false, italic: Bool = false) -> NSFont {
        var font = family == "system" ? NSFont.systemFont(ofSize: size) : (NSFont(name: family, size: size) ?? NSFont.systemFont(ofSize: size))
        let manager = NSFontManager.shared
        if bold { font = manager.convert(font, toHaveTrait: .boldFontMask) }
        if italic { font = manager.convert(font, toHaveTrait: .italicFontMask) }
        return font
    }

    static func kindSize(_ kind: RichParagraph.Kind, base: Double) -> Double {
        switch kind {
        case .title: 20
        case .subtitle: 16
        case .small: max(base - 3, 9)
        default: base
        }
    }

    static func family(of font: NSFont) -> String {
        let name = font.familyName ?? ""
        return name.hasPrefix(".") || name == NSFont.systemFont(ofSize: 12).familyName ? "system" : name
    }

    /// Paragraphes du texte (les puces dessinées sont ignorées).
    static func paragraphs(from text: NSAttributedString, font defaultFont: String, size defaultSize: Double) -> [RichParagraph] {
        let string = text.string as NSString
        var out: [RichParagraph] = []
        var location = 0
        repeat {
            let range = string.paragraphRange(for: NSRange(location: location, length: 0))
            var content = range
            if content.length > 0, string.character(at: NSMaxRange(content) - 1) == 10 { content.length -= 1 }
            var paragraph = RichParagraph()
            if range.length > 0 || location < string.length {
                let at = min(range.location, max(text.length - 1, 0))
                if text.length > 0 {
                    paragraph.kind = (text.attribute(.mailsKind, at: at, effectiveRange: nil) as? String).flatMap(RichParagraph.Kind.init) ?? .paragraph
                    paragraph.indent = text.attribute(.mailsIndent, at: at, effectiveRange: nil) as? Int ?? 0
                    if let style = text.attribute(.paragraphStyle, at: at, effectiveRange: nil) as? NSParagraphStyle {
                        paragraph.align = style.alignment == .center ? .center : style.alignment == .right ? .right : .left
                    }
                }
            }
            let base = kindSize(paragraph.kind, base: defaultSize)
            if content.length > 0 {
                text.enumerateAttributes(in: content) { attrs, sub, _ in
                    guard attrs[.mailsMarker] == nil else { return }
                    if let picture = attrs[.attachment] as? InlineImageAttachment {
                        paragraph.runs.append(RichRun(RichImage.placeholder, image: picture.info))
                        return
                    }
                    if attrs[.attachment] != nil { return }  // une pièce AppKit étrangère (collage) : sans image connue, elle ne part pas
                    var run = RichRun(string.substring(with: sub))
                    if let font = attrs[.font] as? NSFont {
                        let traits = NSFontManager.shared.traits(of: font)
                        run.bold = traits.contains(.boldFontMask) && paragraph.kind != .title && paragraph.kind != .subtitle
                        run.italic = traits.contains(.italicFontMask)
                        let family = family(of: font)
                        if family != defaultFont, family != "system" || defaultFont != "system" { run.font = family == "system" ? nil : family }
                        if abs(Double(font.pointSize) - base) > 0.1 { run.size = Double(font.pointSize) }
                    }
                    run.underline = (attrs[.underlineStyle] as? Int ?? 0) != 0
                    run.strike = (attrs[.strikethroughStyle] as? Int ?? 0) != 0
                    run.color = attrs[.mailsColor] as? String
                    if let link = attrs[.link] { run.link = (link as? URL)?.absoluteString ?? link as? String }
                    paragraph.runs.append(run)
                }
            }
            out.append(paragraph)
            location = NSMaxRange(range)
        } while location < string.length
        if string.length > 0, string.character(at: string.length - 1) == 10 { out.append(RichParagraph()) }
        return out
    }

    /// Texte AppKit dessiné dans le panneau, couleurs du thème.
    static func attributed(_ paragraphs: [RichParagraph], font defaultFont: String, size defaultSize: Double) -> NSAttributedString {
        let out = NSMutableAttributedString()
        var number = 0
        for (index, p) in paragraphs.enumerated() {
            number = p.kind == .numbered ? number + 1 : 0
            let base = kindSize(p.kind, base: defaultSize)
            let style = NSMutableParagraphStyle()
            style.alignment = p.align == .center ? .center : p.align == .right ? .right : .left
            style.lineSpacing = 4
            style.paragraphSpacingBefore = p.kind == .title || p.kind == .subtitle ? 6 : 0
            let indent = CGFloat(p.indent) * 24
            let hang: CGFloat = p.kind == .bullet || p.kind == .numbered ? 22 : p.kind == .quote ? 14 : 0
            style.firstLineHeadIndent = indent + (p.kind == .quote ? hang : 0)
            style.headIndent = indent + hang
            if hang > 0, p.kind != .quote { style.tabStops = [NSTextTab(textAlignment: .left, location: indent + hang)] }
            let paragraphAttrs: [NSAttributedString.Key: Any] = [.paragraphStyle: style, .mailsKind: p.kind.rawValue, .mailsIndent: p.indent]
            let bold = p.kind == .title || p.kind == .subtitle
            let textColor = p.kind == .quote ? NSColor(Theme.textMuted) : NSColor(Theme.textStrong)
            if p.kind == .bullet || p.kind == .numbered {
                var marker = paragraphAttrs
                marker[.mailsMarker] = true
                marker[.font] = baseFont(defaultFont, size: base)
                marker[.foregroundColor] = NSColor(Theme.textMuted)
                out.append(NSAttributedString(string: p.kind == .bullet ? "•\t" : "\(number).\t", attributes: marker))
            }
            for run in p.runs where !run.text.isEmpty {
                if let info = run.image {
                    guard let picture = RichImages.cache[info.id] else { continue }
                    let piece = NSMutableAttributedString(attachment: InlineImageAttachment(info: info, image: picture))
                    piece.addAttributes(paragraphAttrs, range: NSRange(location: 0, length: piece.length))
                    out.append(piece)
                    continue
                }
                var attrs = paragraphAttrs
                attrs[.font] = baseFont(run.font ?? defaultFont, size: run.size ?? base, bold: bold || run.bold, italic: run.italic)
                attrs[.foregroundColor] = run.color.flatMap(NSColor.init(hexString:)) ?? textColor
                if let color = run.color { attrs[.mailsColor] = color }
                if run.underline { attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue }
                if run.strike { attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
                if let link = run.link, let safe = RichText.safeLink(link) { attrs[.link] = safe }
                out.append(NSAttributedString(string: run.text, attributes: attrs))
            }
            if index < paragraphs.count - 1 {
                var attrs = paragraphAttrs
                attrs[.font] = baseFont(defaultFont, size: base)
                attrs[.foregroundColor] = textColor
                out.append(NSAttributedString(string: "\n", attributes: attrs))
            }
        }
        return out
    }

    static func typing(font: String, size: Double) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 4
        return [.font: baseFont(font, size: size), .foregroundColor: NSColor(Theme.textStrong), .paragraphStyle: style,
                .mailsKind: RichParagraph.Kind.paragraph.rawValue, .mailsIndent: 0]
    }

    /// Le texte n'a aucune mise en forme : il reste un simple texte.
    static func isPlain(_ paragraphs: [RichParagraph]) -> Bool {
        paragraphs.allSatisfy { p in
            p.kind == .paragraph && p.align == .left && p.indent == 0
                && p.runs.allSatisfy { !$0.bold && !$0.italic && !$0.underline && !$0.strike && $0.color == nil && $0.font == nil && $0.size == nil && $0.link == nil && $0.image == nil }
        }
    }

    static func decode(_ data: Data?) -> [RichParagraph]? {
        data.flatMap { try? JSONDecoder().decode([RichParagraph].self, from: $0) }
    }

    /// HTML du texte écrit (avant le message cité) pour l'envoi.
    static func writtenHTML(for draft: Draft) -> String? {
        guard let paragraphs = decode(draft.bodyRich), !isPlain(paragraphs) else { return nil }
        var kept = paragraphs
        if let header = draft.quoteHeader, let cut = kept.firstIndex(where: { $0.text.contains(header) }) { kept = Array(kept[..<cut]) }
        while kept.last?.text.trimmingCharacters(in: .whitespaces).isEmpty == true { kept.removeLast() }
        return RichText.html(kept, font: ComposeDefaults.font == "system" ? nil : ComposeDefaults.font, size: ComposeDefaults.size)
    }
}

// MARK: Vue de texte

/// Vue de texte du message : raccourcis de mise en forme, listes qui se prolongent, collage nettoyé.
/// Défilement du texte qui prend les fichiers glissés sous les dernières lignes.
final class DropScrollView: NSScrollView {
    var onFileDrag: ((Bool) -> Void)?
    var onFiles: (([URL]) -> Void)?

    private func files(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !files(sender).isEmpty else { return [] }
        onFileDrag?(true)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { files(sender).isEmpty ? [] : .copy }
    override func draggingExited(_ sender: NSDraggingInfo?) { onFileDrag?(false) }
    override func draggingEnded(_ sender: NSDraggingInfo) { onFileDrag?(false) }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { !files(sender).isEmpty }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = files(sender)
        onFileDrag?(false)
        guard !urls.isEmpty else { return false }
        onFiles?(urls)
        return true
    }
}

/// Entrée de menu qui porte son action (les menus de l'éditeur sont construits à la volée).
final class ImageMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) non pris en charge") }

    @objc private func run() { handler() }
}

final class RichTextView: NSTextView {
    weak var format: FormatState?
    var onCommand: (() -> Void)?

    /// Fichiers glissés sur le texte : ils ne s'y collent pas, ils deviennent des pièces jointes (le panneau s'encadre et se floute).
    var onFileDrag: ((Bool) -> Void)?
    var onFiles: (([URL]) -> Void)?
    /// Une image du texte : voir en taille réelle, ou la remettre en pièce jointe (Content-ID).
    var onOpenImage: ((String) -> Void)?
    var onDetachImage: ((String) -> Void)?

    override var acceptableDragTypes: [NSPasteboard.PasteboardType] {
        var types = super.acceptableDragTypes
        if !types.contains(.fileURL) { types.append(.fileURL) }
        return types
    }

    private func files(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !files(sender).isEmpty else { return super.draggingEntered(sender) }
        onFileDrag?(true)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        files(sender).isEmpty ? super.draggingUpdated(sender) : .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onFileDrag?(false)
        super.draggingExited(sender)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        files(sender).isEmpty ? super.prepareForDragOperation(sender) : true
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = files(sender)
        guard !urls.isEmpty else { return super.performDragOperation(sender) }
        onFileDrag?(false)
        onFiles?(urls)
        return true
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        if let sender, !files(sender).isEmpty { return }
        super.concludeDragOperation(sender)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        onFileDrag?(false)
        super.draggingEnded(sender)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self, event.modifierFlags.contains(.command) else { return super.performKeyEquivalent(with: event) }
        let shift = event.modifierFlags.contains(.shift)
        switch (event.charactersIgnoringModifiers?.lowercased() ?? "", shift) {
        case ("b", false): toggleTrait(.boldFontMask)
        case ("i", false): toggleTrait(.italicFontMask)
        case ("u", false): toggleLine(.underlineStyle)
        case ("k", false): format?.linkRequest += 1
        case ("7", true), ("&", true): setKind(.numbered, toggle: true)
        case ("8", true), ("*", true): setKind(.bullet, toggle: true)
        case ("[", false): changeIndent(-1)
        case ("]", false): changeIndent(1)
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    private var defaults: (font: String, size: Double) { (ComposeDefaults.font, ComposeDefaults.size) }

    private func model() -> [RichParagraph] {
        RichConvert.paragraphs(from: attributedString(), font: defaults.font, size: defaults.size)
    }

    /// Indice du paragraphe et décalage dans son texte (puce exclue) pour une position.
    private func locate(_ location: Int) -> (index: Int, offset: Int) {
        let string = self.string as NSString
        var index = 0, start = 0
        while true {
            let range = string.paragraphRange(for: NSRange(location: start, length: 0))
            if location < NSMaxRange(range) || NSMaxRange(range) >= string.length {
                var marker = 0
                if let storage = textStorage, range.length > 0 {
                    storage.enumerateAttribute(.mailsMarker, in: range) { value, sub, _ in if value != nil { marker += sub.length } }
                }
                return (index, max(0, location - range.location - marker))
            }
            start = NSMaxRange(range)
            index += 1
        }
    }

    private func position(_ index: Int, _ offset: Int) -> Int {
        let string = self.string as NSString
        var start = 0
        for _ in 0..<index {
            let range = string.paragraphRange(for: NSRange(location: start, length: 0))
            if NSMaxRange(range) >= string.length { break }
            start = NSMaxRange(range)
        }
        var marker = 0
        let range = string.paragraphRange(for: NSRange(location: min(start, string.length), length: 0))
        if let storage = textStorage, range.length > 0 {
            storage.enumerateAttribute(.mailsMarker, in: range) { value, sub, _ in if value != nil { marker += sub.length } }
        }
        return min(start + marker + offset, string.length)
    }

    /// Remplace tout le texte par ces paragraphes, en gardant la sélection ; annulable.
    func rebuild(_ paragraphs: [RichParagraph]) {
        let selection = selectedRange()
        let from = locate(selection.location), to = locate(NSMaxRange(selection))
        let new = RichConvert.attributed(paragraphs, font: defaults.font, size: defaults.size)
        let all = NSRange(location: 0, length: (string as NSString).length)
        guard shouldChangeText(in: all, replacementString: new.string) else { return }
        textStorage?.setAttributedString(new)
        didChangeText()
        let start = position(from.index, from.offset), end = position(to.index, to.offset)
        setSelectedRange(NSRange(location: start, length: max(0, end - start)))
        onCommand?()
    }

    private func selectedParagraphs() -> ClosedRange<Int> {
        let selection = selectedRange()
        return locate(selection.location).index...locate(max(selection.location, NSMaxRange(selection) - (selection.length > 0 ? 1 : 0))).index
    }

    func setKind(_ kind: RichParagraph.Kind, toggle: Bool = false) {
        var paragraphs = model()
        let range = selectedParagraphs()
        let all = range.allSatisfy { paragraphs.indices.contains($0) && paragraphs[$0].kind == kind }
        for i in range where paragraphs.indices.contains(i) {
            paragraphs[i].kind = toggle && all ? .paragraph : kind
            if kind == .title || kind == .subtitle { paragraphs[i].runs = paragraphs[i].runs.map { var r = $0; r.size = nil; return r } }
        }
        rebuild(paragraphs)
    }

    /// Cite un passage au curseur (maquette `citation.html`, C) : la ligne d'attribution la première fois, l'extrait,
    /// puis une ligne vide où répondre.
    func insertExcerpt(_ text: String, attribution: String?) {
        var paragraphs = model()
        let at = locate(selectedRange().location).index
        let currentEmpty = !paragraphs.indices.contains(at) || paragraphs[at].text.trimmingCharacters(in: .whitespaces).isEmpty
        var added: [RichParagraph] = []
        if let attribution, !paragraphs.contains(where: { $0.kind == .quote }) {
            added.append(RichParagraph(.small, runs: [RichRun(attribution)]))
        }
        for line in text.components(separatedBy: .newlines) {
            let clean = line.trimmingCharacters(in: .whitespaces)
            if !clean.isEmpty { added.append(RichParagraph(.quote, runs: [RichRun(clean)])) }
        }
        guard !added.isEmpty else { return }
        added.append(RichParagraph(.paragraph, runs: [RichRun("")]))
        let start: Int
        if currentEmpty, paragraphs.indices.contains(at) {
            paragraphs.replaceSubrange(at...at, with: added)
            start = at
        } else {
            start = min(at + 1, paragraphs.count)
            paragraphs.insert(contentsOf: added, at: start)
        }
        rebuild(paragraphs)
        setSelectedRange(NSRange(location: position(start + added.count - 1, 0), length: 0))
        scrollRangeToVisible(selectedRange())
        window?.makeFirstResponder(self)
    }

    // MARK: Images dans le texte (maquette `apercu_destinataire.html`)

    /// Place l'image dans son propre paragraphe, centré, à la suite du paragraphe courant (ou à sa place s'il est vide) ; une ligne vide la suit.
    func insertInlineImage(_ info: RichImage) {
        var paragraphs = model()
        let at = locate(selectedRange().location).index
        let picture = RichParagraph(align: .center, runs: [RichRun(RichImage.placeholder, image: info)])
        let empty = RichParagraph(runs: [RichRun("")])
        let start: Int
        if paragraphs.indices.contains(at), paragraphs[at].text.trimmingCharacters(in: .whitespaces).isEmpty {
            paragraphs.replaceSubrange(at...at, with: [picture, empty])
            start = at
        } else {
            start = min(at + 1, paragraphs.count)
            paragraphs.insert(contentsOf: [picture, empty], at: start)
        }
        rebuild(paragraphs)
        setSelectedRange(NSRange(location: position(start + 1, 0), length: 0))
        scrollRangeToVisible(selectedRange())
        window?.makeFirstResponder(self)
    }

    func setImageWidth(_ id: String, to width: Int) {
        var paragraphs = model()
        for i in paragraphs.indices {
            for j in paragraphs[i].runs.indices {
                guard var info = paragraphs[i].runs[j].image, info.id == id else { continue }
                info.width = width
                paragraphs[i].runs[j].image = info
            }
        }
        rebuild(paragraphs)
    }

    /// Retire l'image du texte ; l'appelant la remet parmi les pièces jointes.
    func removeInlineImage(_ id: String) {
        var paragraphs = model()
        for i in paragraphs.indices { paragraphs[i].runs.removeAll { $0.image?.id == id } }
        rebuild(paragraphs)
    }

    /// L'image sous un clic, s'il y en a une (le paragraphe de l'image ne contient qu'elle).
    private func inlineImage(at point: NSPoint) -> RichImage? {
        guard let storage = textStorage, storage.length > 0 else { return nil }
        let index = characterIndexForInsertion(at: point)
        for candidate in [index, index - 1] where candidate >= 0 && candidate < storage.length {
            if let picture = storage.attribute(.attachment, at: candidate, effectiveRange: nil) as? InlineImageAttachment { return picture.info }
        }
        return nil
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2, let info = inlineImage(at: convert(event.locationInWindow, from: nil)) {
            onOpenImage?(info.id)
            return
        }
        super.mouseDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let info = inlineImage(at: convert(event.locationInWindow, from: nil)) else { return super.menu(for: event) }
        let menu = NSMenu()
        menu.addItem(ImageMenuItem(title: L("compose.image.real")) { [weak self] in self?.onOpenImage?(info.id) })
        menu.addItem(.separator())
        let sizes = NSMenuItem(title: L("compose.image.size"), action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        for width in [25, 50, 75, 100] {
            let item = ImageMenuItem(title: "\(width) %") { [weak self] in self?.setImageWidth(info.id, to: width) }
            item.state = info.width == width ? .on : .off
            submenu.addItem(item)
        }
        sizes.submenu = submenu
        menu.addItem(sizes)
        menu.addItem(.separator())
        menu.addItem(ImageMenuItem(title: L("compose.image.toAttachment")) { [weak self] in
            self?.removeInlineImage(info.id)
            self?.onDetachImage?(info.id)
        })
        return menu
    }

    func setAlign(_ align: RichParagraph.Align) {
        var paragraphs = model()
        for i in selectedParagraphs() where paragraphs.indices.contains(i) { paragraphs[i].align = align }
        rebuild(paragraphs)
    }

    func changeIndent(_ delta: Int) {
        var paragraphs = model()
        for i in selectedParagraphs() where paragraphs.indices.contains(i) { paragraphs[i].indent = min(max(paragraphs[i].indent + delta, 0), 6) }
        rebuild(paragraphs)
    }

    /// Applique une modification aux caractères choisis, ou à ce qui va s'écrire s'il n'y a pas de sélection.
    private func modify(_ change: (inout [NSAttributedString.Key: Any]) -> Void) {
        let range = selectedRange()
        if range.length == 0 {
            var attrs = typingAttributes
            change(&attrs)
            typingAttributes = attrs
            onCommand?()
            return
        }
        guard let storage = textStorage, shouldChangeText(in: range, replacementString: nil) else { return }
        storage.beginEditing()
        storage.enumerateAttributes(in: range) { attrs, sub, _ in
            guard attrs[.mailsMarker] == nil else { return }
            var copy = attrs
            change(&copy)
            storage.setAttributes(copy, range: sub)
        }
        storage.endEditing()
        didChangeText()
        onCommand?()
    }

    private var currentAttributes: [NSAttributedString.Key: Any] {
        let range = selectedRange()
        guard range.length > 0, let storage = textStorage, range.location < storage.length else { return typingAttributes }
        return storage.attributes(at: range.location, effectiveRange: nil)
    }

    func toggleTrait(_ trait: NSFontTraitMask) {
        let on = (currentAttributes[.font] as? NSFont).map { NSFontManager.shared.traits(of: $0).contains(trait) } ?? false
        modify { attrs in
            guard let font = attrs[.font] as? NSFont else { return }
            attrs[.font] = on ? NSFontManager.shared.convert(font, toNotHaveTrait: trait) : NSFontManager.shared.convert(font, toHaveTrait: trait)
        }
    }

    func toggleLine(_ key: NSAttributedString.Key) {
        let on = (currentAttributes[key] as? Int ?? 0) != 0
        modify { attrs in attrs[key] = on ? nil : NSUnderlineStyle.single.rawValue }
    }

    func setColor(_ hex: String?) {
        modify { attrs in
            attrs[.mailsColor] = hex
            let quote = (attrs[.mailsKind] as? String) == RichParagraph.Kind.quote.rawValue
            attrs[.foregroundColor] = hex.flatMap(NSColor.init(hexString:)) ?? NSColor(quote ? Theme.textMuted : Theme.textStrong)
        }
    }

    func setFont(_ family: String) {
        modify { attrs in
            guard let font = attrs[.font] as? NSFont else { return }
            let traits = NSFontManager.shared.traits(of: font)
            attrs[.font] = RichConvert.baseFont(family, size: font.pointSize, bold: traits.contains(.boldFontMask), italic: traits.contains(.italicFontMask))
        }
    }

    func setSize(_ size: Double) {
        modify { attrs in
            guard let font = attrs[.font] as? NSFont else { return }
            attrs[.font] = NSFontManager.shared.convert(font, toSize: size)
        }
    }

    func setLink(_ link: String?) {
        modify { attrs in attrs[.link] = link.flatMap(RichText.safeLink) }
    }

    /// Retire la mise en forme des caractères choisis et remet leurs paragraphes en texte simple.
    func clearFormatting() {
        var paragraphs = model()
        let range = selectedParagraphs()
        for i in range where paragraphs.indices.contains(i) {
            paragraphs[i] = RichParagraph(runs: [RichRun(paragraphs[i].text)])
        }
        rebuild(paragraphs)
    }

    // Les listes se prolongent avec ↩ ; une puce vide, ou ⌫ au début du texte, sort de la liste.
    override func insertNewline(_ sender: Any?) {
        let (index, offset) = locate(selectedRange().location)
        var paragraphs = model()
        guard paragraphs.indices.contains(index), paragraphs[index].kind == .bullet || paragraphs[index].kind == .numbered else {
            return super.insertNewline(sender)
        }
        if paragraphs[index].text.isEmpty {
            paragraphs[index].kind = .paragraph
            return rebuild(paragraphs)
        }
        super.insertNewline(sender)
        _ = offset
        paragraphs = model()
        rebuild(paragraphs)
    }

    override func deleteBackward(_ sender: Any?) {
        let selection = selectedRange()
        let (index, offset) = locate(selection.location)
        var paragraphs = model()
        if selection.length == 0, offset == 0, paragraphs.indices.contains(index), paragraphs[index].kind != .paragraph {
            paragraphs[index].kind = .paragraph
            return rebuild(paragraphs)
        }
        super.deleteBackward(sender)
    }

    /// Un collage riche garde le gras, l'italique, les liens et les listes simples ; le reste est retiré.
    override func paste(_ sender: Any?) {
        let board = NSPasteboard.general
        guard let rich = [NSPasteboard.PasteboardType.rtf, .html].lazy.compactMap({ type -> NSAttributedString? in
            guard let data = board.data(forType: type) else { return nil }
            let kind: NSAttributedString.DocumentType = type == .rtf ? .rtf : .html
            return try? NSAttributedString(data: data, options: [.documentType: kind], documentAttributes: nil)
        }).first else { return super.paste(sender) }
        var runs: [RichRun] = []
        rich.enumerateAttributes(in: NSRange(location: 0, length: rich.length)) { attrs, range, _ in
            var run = RichRun((rich.string as NSString).substring(with: range))
            if let font = attrs[.font] as? NSFont {
                let traits = NSFontManager.shared.traits(of: font)
                run.bold = traits.contains(.boldFontMask)
                run.italic = traits.contains(.italicFontMask)
            }
            if let link = attrs[.link] { run.link = (link as? URL)?.absoluteString ?? link as? String }
            runs.append(run)
        }
        let cleaned = NSMutableAttributedString()
        for run in runs {
            var attrs = typingAttributes
            attrs[.mailsMarker] = nil
            attrs[.mailsColor] = nil
            attrs[.foregroundColor] = NSColor(Theme.textStrong)
            let size = (attrs[.font] as? NSFont).map { Double($0.pointSize) } ?? ComposeDefaults.size
            attrs[.font] = RichConvert.baseFont(ComposeDefaults.font, size: size, bold: run.bold, italic: run.italic)
            if let link = run.link, let safe = RichText.safeLink(link) { attrs[.link] = safe }
            cleaned.append(NSAttributedString(string: run.text.replacingOccurrences(of: "\u{2028}", with: "\n"), attributes: attrs))
        }
        let range = selectedRange()
        guard shouldChangeText(in: range, replacementString: cleaned.string) else { return }
        textStorage?.replaceCharacters(in: range, with: cleaned)
        didChangeText()
        setSelectedRange(NSRange(location: range.location + cleaned.length, length: 0))
    }

    /// Lit la mise en forme sous le curseur pour allumer les boutons.
    func publishState() {
        guard let format else { return }
        let attrs = currentAttributes
        if let font = attrs[.font] as? NSFont {
            let traits = NSFontManager.shared.traits(of: font)
            let kind = (attrs[.mailsKind] as? String).flatMap(RichParagraph.Kind.init) ?? .paragraph
            format.bold = traits.contains(.boldFontMask) && kind != .title && kind != .subtitle
            format.italic = traits.contains(.italicFontMask)
            format.font = RichConvert.family(of: font)
            format.size = Double(font.pointSize)
            format.kind = kind
        }
        format.underline = (attrs[.underlineStyle] as? Int ?? 0) != 0
        format.strike = (attrs[.strikethroughStyle] as? Int ?? 0) != 0
        format.color = attrs[.mailsColor] as? String
        let style = attrs[.paragraphStyle] as? NSParagraphStyle
        format.align = style?.alignment == .center ? .center : style?.alignment == .right ? .right : .left
        format.hasSelection = selectedRange().length > 0
    }

    /// Mise en page automatique du texte écrit (le message cité reste tel quel) ; annulable.
    func applyAuto(_ paragraphs: [RichParagraph], before quoteHeader: String?) {
        var current = model()
        var rest: [RichParagraph] = []
        if let quoteHeader, let cut = current.firstIndex(where: { $0.text.contains(quoteHeader) }) {
            rest = Array(current[cut...])
            current = Array(current[..<cut])
        }
        rebuild(paragraphs + (rest.isEmpty ? [] : [RichParagraph()] + rest))
    }

    /// Texte écrit, pour la mise en page automatique.
    func writtenText(before quoteHeader: String?) -> String {
        var paragraphs = model()
        if let quoteHeader, let cut = paragraphs.firstIndex(where: { $0.text.contains(quoteHeader) }) { paragraphs = Array(paragraphs[..<cut]) }
        return RichText.plain(paragraphs)
    }
}

// MARK: Pont SwiftUI

/// Éditeur du message dans le panneau d'écriture (maquette `maquettes/mise_en_page.html`).
struct RichEditor: NSViewRepresentable {
    @Environment(AppModel.self) private var model
    let handle: TextViewHandle
    let format: FormatState
    let prompt: String
    var onFileDrag: (Bool) -> Void = { _ in }
    var onFiles: ([URL]) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(model: model, format: format) }

    func makeNSView(context: Context) -> NSScrollView {
        // Sous le texte, la zone vide appartient au défilement : lui aussi reçoit les fichiers.
        let scroll = DropScrollView()
        scroll.borderType = .noBorder
        scroll.onFileDrag = onFileDrag
        scroll.onFiles = onFiles
        scroll.registerForDraggedTypes([.fileURL])
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let textView = RichTextView(frame: scroll.contentView.bounds)
        textView.updateDragTypeRegistration()
        textView.autoresizingMask = [.width]
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = true
        textView.isRichText = true
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.importsGraphics = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = true
        textView.textContainerInset = NSSize(width: 0, height: 4)
        textView.insertionPointColor = NSColor(Theme.textStrong)
        textView.linkTextAttributes = [.foregroundColor: NSColor(Theme.accent), .underlineStyle: NSUnderlineStyle.single.rawValue,
                                       .cursor: NSCursor.pointingHand]
        textView.typingAttributes = RichConvert.typing(font: ComposeDefaults.font, size: ComposeDefaults.size)
        textView.delegate = context.coordinator
        textView.format = format
        textView.onFileDrag = onFileDrag
        textView.onFiles = onFiles
        textView.onCommand = { [weak coordinator = context.coordinator] in coordinator?.changed() }
        textView.onOpenImage = { [weak model] id in model?.openInlineImage(id) }
        textView.onDetachImage = { [weak model] id in model?.detachInlineImage(id) }
        textView.setAccessibilityLabel(L("mailto.body"))
        scroll.documentView = textView
        context.coordinator.textView = textView
        format.editor = textView
        handle.set(textView)
        context.coordinator.load()
        return scroll
    }

    /// La vue prend la place qu'on lui donne : jamais plus large que le panneau.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 300, height: proposal.height ?? 200)
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.reloadIfNeeded()
        context.coordinator.updateFloatingBar()
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        let model: AppModel
        let format: FormatState
        weak var textView: RichTextView?
        /// Dernier texte écrit vers le brouillon : un autre texte vient d'ailleurs (lien mailto, reprise) et se recharge.
        private var lastBody: String?
        private var floating: NSHostingView<FloatingFormatBar>?

        init(model: AppModel, format: FormatState) {
            self.model = model
            self.format = format
        }

        func load() {
            guard let textView, let draft = model.compose.draft else { return }
            RichImages.fill(from: draft.attachments)
            let text: NSAttributedString
            if let paragraphs = RichConvert.decode(draft.bodyRich) {
                text = RichConvert.attributed(paragraphs, font: ComposeDefaults.font, size: ComposeDefaults.size)
            } else {
                text = NSAttributedString(string: draft.body, attributes: RichConvert.typing(font: ComposeDefaults.font, size: ComposeDefaults.size))
            }
            textView.textStorage?.setAttributedString(text)
            textView.undoManager?.removeAllActions()
            // Réponse, transfert : on écrit au-dessus du texte repris.
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            lastBody = draft.body
            textView.publishState()
        }

        func reloadIfNeeded() {
            guard let draft = model.compose.draft else { return }
            if draft.body != lastBody, draft.body != textView?.string { load() }
        }

        func changed() {
            guard let textView else { return }
            let paragraphs = RichConvert.paragraphs(from: textView.attributedString(), font: ComposeDefaults.font, size: ComposeDefaults.size)
            let plain = textView.string
            lastBody = plain
            model.compose.draft?.body = plain
            model.compose.draft?.bodyRich = RichConvert.isPlain(paragraphs) ? nil : try? JSONEncoder().encode(paragraphs)
            textView.publishState()
        }

        func textDidChange(_ notification: Notification) { changed() }

        func textViewDidChangeSelection(_ notification: Notification) {
            textView?.publishState()
            updateFloatingBar()
        }

        /// Petite barre au-dessus de la sélection, si elle est activée dans les réglages.
        func updateFloatingBar() {
            guard let textView else { return }
            let range = textView.selectedRange()
            guard ComposeDefaults.floatingBar, range.length > 0, textView.window?.firstResponder === textView else {
                floating?.removeFromSuperview()
                floating = nil
                return
            }
            let screen = textView.firstRect(forCharacterRange: range, actualRange: nil)
            guard let window = textView.window, screen != .zero else { return }
            let rect = textView.convert(window.convertFromScreen(screen), from: nil)
            let bar = floating ?? {
                let host = NSHostingView(rootView: FloatingFormatBar(format: format))
                textView.addSubview(host)
                floating = host
                return host
            }()
            let size = bar.fittingSize
            let x = min(max(rect.minX, 4), max(textView.bounds.width - size.width - 4, 4))
            let y = max(rect.minY - size.height - 6, 0)
            bar.frame = NSRect(x: x, y: y, width: size.width, height: size.height)
        }
    }
}
