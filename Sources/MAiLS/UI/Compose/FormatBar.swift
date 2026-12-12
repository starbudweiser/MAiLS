import MAiLSCore
import SwiftUI

/// Bouton carré de la barre de mise en page : allumé quand le texte sous le curseur porte ce style.
private struct FormatButton: View {
    let symbol: String
    let help: String
    var on = false
    let action: () -> Void
    @Environment(\.colorZone) private var zone

    var body: some View {
        let look = ColorPrefs.shared.style(zone).primary
        Button(action: action) {
            Image(systemName: symbol)
                .font(Theme.font(12.5, .medium))
                .foregroundStyle(on ? look.ink : Theme.text)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(on ? look.fill : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Menu compact de la barre (style, police, taille, alignement, couleur).
private struct FormatMenuStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.font(12))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.floatingControl))
            .contentShape(Rectangle())
    }
}

private struct BarSeparator: View {
    var body: some View { Rectangle().fill(Theme.separator).frame(width: 1, height: 18).padding(.horizontal, 3) }
}

private func menuLabel(_ text: String) -> some View {
    HStack(spacing: 4) {
        Text(text).lineLimit(1)
        Image(systemName: "chevron.down").font(Theme.font(8, .semibold)).foregroundStyle(Theme.textMuted)
    }
}

/// Barre fixe au-dessus du texte (maquette `maquettes/mise_en_page.html`).
struct FormatBar: View {
    let format: FormatState
    let onAuto: () -> Void
    var onImage: () -> Void = {}
    @State private var linkShown = false
    @State private var linkText = ""

    private var editor: RichTextView? { format.editor }

    var body: some View {
        FormatWrapLayout(spacing: 2) {
            Menu {
                ForEach([RichParagraph.Kind.paragraph, .title, .subtitle, .small], id: \.self) { kind in
                    Button(L("format.kind.\(kind.rawValue)")) { editor?.setKind(kind) }
                }
            } label: { menuLabel(L("format.kind.\(kindLabel)")) }
                .menuStyle(.button).buttonStyle(FormatMenuStyle()).menuIndicator(.hidden).fixedSize()
                .help(L("format.kind"))
            Menu {
                ForEach(ComposeDefaults.fonts, id: \.self) { font in Button(ComposeDefaults.label(font)) { editor?.setFont(font) } }
            } label: { menuLabel(ComposeDefaults.label(format.font)) }
                .menuStyle(.button).buttonStyle(FormatMenuStyle()).menuIndicator(.hidden).fixedSize()
                .help(L("format.font"))
            Menu {
                ForEach(ComposeDefaults.sizes, id: \.self) { size in Button(String(Int(size))) { editor?.setSize(size) } }
            } label: { menuLabel(String(Int(format.size.rounded()))) }
                .menuStyle(.button).buttonStyle(FormatMenuStyle()).menuIndicator(.hidden).fixedSize()
                .help(L("format.size"))
            BarSeparator()
            FormatButton(symbol: "bold", help: L("format.bold") + " (⌘B)", on: format.bold) { editor?.toggleTrait(.boldFontMask) }
            FormatButton(symbol: "italic", help: L("format.italic") + " (⌘I)", on: format.italic) { editor?.toggleTrait(.italicFontMask) }
            FormatButton(symbol: "underline", help: L("format.underline") + " (⌘U)", on: format.underline) { editor?.toggleLine(.underlineStyle) }
            FormatButton(symbol: "strikethrough", help: L("format.strike"), on: format.strike) { editor?.toggleLine(.strikethroughStyle) }
            ColorMenu(format: format)
            BarSeparator()
            FormatButton(symbol: "list.bullet", help: L("format.bullets") + " (⇧⌘8)", on: format.kind == .bullet) { editor?.setKind(.bullet, toggle: true) }
            FormatButton(symbol: "list.number", help: L("format.numbers") + " (⇧⌘7)", on: format.kind == .numbered) { editor?.setKind(.numbered, toggle: true) }
            FormatButton(symbol: "decrease.indent", help: L("format.outdent") + " (⌘[)") { editor?.changeIndent(-1) }
            FormatButton(symbol: "increase.indent", help: L("format.indent") + " (⌘])") { editor?.changeIndent(1) }
            FormatButton(symbol: "text.quote", help: L("format.quote"), on: format.kind == .quote) { editor?.setKind(.quote, toggle: true) }
            BarSeparator()
            FormatButton(symbol: "photo", help: L("compose.image.insertFile")) { onImage() }
            FormatButton(symbol: "link", help: L("format.link") + " (⌘K)") { linkShown = true }
                .popover(isPresented: $linkShown, arrowEdge: .bottom) { linkEditor }
            Menu {
                Button { editor?.setAlign(.left) } label: { Label(L("format.align.left"), systemImage: "text.alignleft") }
                Button { editor?.setAlign(.center) } label: { Label(L("format.align.center"), systemImage: "text.aligncenter") }
                Button { editor?.setAlign(.right) } label: { Label(L("format.align.right"), systemImage: "text.alignright") }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: format.align == .center ? "text.aligncenter" : format.align == .right ? "text.alignright" : "text.alignleft")
                    Image(systemName: "chevron.down").font(Theme.font(8, .semibold)).foregroundStyle(Theme.textMuted)
                }
            }
            .menuStyle(.button).buttonStyle(FormatMenuStyle()).menuIndicator(.hidden).fixedSize()
            .help(L("format.align"))
            BarSeparator()
            FormatButton(symbol: "eraser", help: L("format.clear")) { editor?.clearFormatting() }
            BarSeparator()
            AutoButton(format: format, action: onAuto)
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: format.linkRequest) { linkShown = true }
    }

    private var kindLabel: String {
        [.title, .subtitle, .small].contains(format.kind) ? format.kind.rawValue : RichParagraph.Kind.paragraph.rawValue
    }

    private var linkEditor: some View {
        HStack(spacing: 8) {
            TextField(L("format.link.prompt"), text: $linkText)
                .textFieldStyle(.plain).font(Theme.font(12.5))
                .padding(.horizontal, 10).frame(width: 260, height: 30)
                .rounded(Theme.floatingControl, radius: Theme.R.button)
                .onSubmit(applyLink)
            Button(L("format.link.apply"), action: applyLink).buttonStyle(FlatButtonStyle(kind: .primary, compact: true))
            Button(L("format.link.remove")) { editor?.setLink(nil); linkShown = false }.buttonStyle(FlatButtonStyle(compact: true))
        }
        .padding(10)
    }

    private func applyLink() {
        editor?.setLink(linkText.isEmpty ? nil : linkText)
        linkText = ""
        linkShown = false
    }
}

/// Couleur du texte : pastille de la couleur en cours, menu des couleurs lisibles chez le destinataire.
private struct ColorMenu: View {
    let format: FormatState
    var body: some View {
        Menu {
            ForEach(TextColors.all, id: \.key) { entry in
                Button { format.editor?.setColor(entry.hex) } label: {
                    Label { Text(L("format.color.\(entry.key)")) } icon: {
                        Image(nsImage: swatch(entry.hex))
                    }
                }
            }
        } label: {
            Circle().fill(format.color.flatMap { NSColor(hexString: $0) }.map(Color.init) ?? Theme.textStrong)
                .frame(width: 13, height: 13)
                .frame(width: 28, height: 28)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help(L("format.color"))
        .accessibilityLabel(L("format.color"))
    }

    private func swatch(_ hex: String?) -> NSImage {
        let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            (hex.flatMap(NSColor.init(hexString:)) ?? NSColor.labelColor).setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
        return image
    }
}

/// « Mise en page auto » : calculée sur ce Mac.
private struct AutoButton: View {
    let format: FormatState
    let action: () -> Void
    @Environment(\.colorZone) private var zone

    var body: some View {
        let look = ColorPrefs.shared.style(zone).primary
        Button(action: action) {
            HStack(spacing: 5) {
                if format.autoWorking { ProgressView().controlSize(.mini) } else { Image(systemName: "wand.and.stars") }
                Text(L("format.auto"))
            }
            .font(Theme.font(12, .medium))
            .foregroundStyle(look.ink)
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(look.fill))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(format.autoWorking)
        .help(L("format.auto.help"))
    }
}

/// Petite barre au-dessus du texte sélectionné (Réglages › Envoi).
struct FloatingFormatBar: View {
    let format: FormatState
    private var editor: RichTextView? { format.editor }

    var body: some View {
        HStack(spacing: 2) {
            FormatButton(symbol: "bold", help: L("format.bold"), on: format.bold) { editor?.toggleTrait(.boldFontMask) }
            FormatButton(symbol: "italic", help: L("format.italic"), on: format.italic) { editor?.toggleTrait(.italicFontMask) }
            FormatButton(symbol: "underline", help: L("format.underline"), on: format.underline) { editor?.toggleLine(.underlineStyle) }
            ColorMenu(format: format)
            FormatButton(symbol: "link", help: L("format.link")) { format.linkRequest += 1 }
            FormatButton(symbol: "eraser", help: L("format.clear")) { editor?.clearFormatting() }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.floating))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.separator, lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        .fixedSize()
    }
}

/// Les boutons passent à la ligne quand la barre est trop étroite ; hauteur de ligne 28.
private struct FormatWrapLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.reduce(0) { $0 + $1.sizeThatFits(.unspecified).width + spacing }
        return CGSize(width: width, height: rows(width, subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, rows(bounds.width, subviews).frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.midY), anchor: .leading, proposal: ProposedViewSize(frame.size))
        }
    }

    private func rows(_ width: CGFloat, _ subviews: Subviews) -> (frames: [CGRect], height: CGFloat) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0
        let row: CGFloat = 28
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            let w = min(size.width, width)
            if x > 0, x + w > width { x = 0; y += row + 4 }
            frames.append(CGRect(x: x, y: y, width: w, height: row))
            x += w + spacing
        }
        return (frames, y + row)
    }
}
