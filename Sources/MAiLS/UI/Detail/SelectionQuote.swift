import AppKit
import SwiftUI

/// Le bouton de la bulle « Citer et répondre » (maquette `citation.html`, C).
struct QuoteBubbleButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) { Label(L("compose.excerpt.bubble"), systemImage: "text.quote") }
            .buttonStyle(FlatButtonStyle(kind: .primary, compact: true))
            .fixedSize()
            .padding(4)
            .background(RoundedRectangle(cornerRadius: Theme.R.row, style: .continuous).fill(Theme.floating))
            .padding(6)
    }
}

/// Bulle posée sous la sélection, dans une petite fenêtre enfant sans bordure : ni une surcouche SwiftUI ni une sous-vue
/// ajoutée au contenu SwiftUI de la fenêtre ne reçoivent le clic au-dessus d'une vue AppKit.
@MainActor
final class QuoteBubbleHost {
    private var panel: NSPanel?

    func hide() {
        guard let panel else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        self.panel = nil
    }

    /// `point` : coordonnées de `view`, sous la fin de la sélection.
    func show(in view: NSView, at point: NSPoint, action: @escaping () -> Void) {
        hide()
        guard let window = view.window else { return }
        let host = NSHostingView(rootView: QuoteBubbleButton { [weak self] in
            self?.hide()
            action()
        })
        let size = host.fittingSize
        let inWindow = view.convert(point, to: nil)
        let onScreen = window.convertPoint(toScreen: inWindow)
        let frame = window.frame
        let x = min(max(onScreen.x - size.width / 2, frame.minX + 4), frame.maxX - size.width - 4)
        let y = max(onScreen.y - 8 - size.height, frame.minY + 4)
        let panel = NSPanel(contentRect: NSRect(x: x, y: y, width: size.width, height: size.height),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.contentView = host
        window.addChildWindow(panel, ordered: .above)
        panel.orderFront(nil)
        self.panel = panel
    }
}

/// Texte de l'affichage Lecture : vue de texte AppKit en lecture seule, sélectionnable, qui propose de citer la sélection.
struct ReadingText: NSViewRepresentable {
    let text: String
    let color: Color
    var onQuote: ((String) -> Void)?

    func makeNSView(context: Context) -> QuotingTextView {
        let view = QuotingTextView()
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.isVerticallyResizable = false
        view.isAutomaticLinkDetectionEnabled = false
        view.setAccessibilityLabel(L("reader.mode.reading"))
        return view
    }

    func updateNSView(_ view: QuotingTextView, context: Context) {
        view.onQuote = onQuote
        // Seulement quand le texte change : la couleur, recréée à chaque passage, ne compte pas (sinon la bulle s'effacerait).
        guard view.string != text else { return }
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 5
        view.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor(color), .paragraphStyle: style,
        ]))
        view.hideBubble()
    }

    /// Hauteur du texte pour la largeur proposée : la vue défile avec le reste du message.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: QuotingTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 600
        guard let container = nsView.textContainer, let layout = nsView.layoutManager else { return nil }
        container.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        layout.ensureLayout(for: container)
        return CGSize(width: width, height: ceil(layout.usedRect(for: container).height))
    }

    final class QuotingTextView: NSTextView {
        var onQuote: ((String) -> Void)? { didSet { if onQuote == nil { bubble.hide() } } }
        private let bubble = QuoteBubbleHost()

        func hideBubble() { bubble.hide() }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if newWindow == nil { bubble.hide() }
            super.viewWillMove(toWindow: newWindow)
        }

        override func mouseDown(with event: NSEvent) {
            bubble.hide()
            super.mouseDown(with: event)
            // NSTextView suit la souris jusqu'au relâché dans `mouseDown` : la sélection est faite ici.
            let range = selectedRange()
            guard let onQuote, range.length > 0 else { return }
            let text = (string as NSString).substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, let window else { return }
            // Sous la fin de la sélection (sa dernière ligne).
            let screen = firstRect(forCharacterRange: NSRange(location: NSMaxRange(range) - 1, length: 1), actualRange: nil)
            let rect = convert(window.convertFromScreen(screen), from: nil)
            let point = NSPoint(x: rect.midX, y: isFlipped ? rect.maxY : rect.minY)
            bubble.show(in: self, at: point) { onQuote(text) }
        }
    }
}

