import AppKit
import MAiLSCore
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// Aperçu d'une signature : sans script, sans contenu distant, liens inactifs.
struct SignatureWebView: NSViewRepresentable {
    let html: String
    var zoom: CGFloat = 1
    var centered = false
    /// Fond de l'aperçu : blanc comme le message, ou le papier d'une signature qui peint le sien.
    var paper = "#ffffff"
    /// Taille du contenu, mesurée après le chargement.
    var onSize: ((CGSize) -> Void)?
    var onElement: ((SignatureRenderer.Element) -> Void)?

    final class Coordinator: NSObject, WKNavigationDelegate {
        var shown = ""
        var onElement: ((SignatureRenderer.Element) -> Void)?
        var onSize: ((CGSize) -> Void)?
        var margin: CGFloat = 14
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard let onSize else { return }
            let zoom = webView.pageZoom, margin = margin
            // Mesure faite par l'application : le JavaScript du contenu reste désactivé.
            webView.evaluateJavaScript("(r => [r.width, r.height])(document.body.firstElementChild.getBoundingClientRect())") { value, _ in
                guard let size = value as? [Double], size.count == 2 else { return }
                onSize(CGSize(width: (CGFloat(size[0]) + margin * 2) * zoom, height: (CGFloat(size[1]) + margin * 2) * zoom))
            }
        }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            if let url = action.request.url, url.scheme == "mails-el" {
                if let element = SignatureRenderer.Element(rawValue: String(url.absoluteString.dropFirst("mails-el:".count))) { onElement?(element) }
                return .cancel
            }
            return action.navigationType == .other ? .allow : .cancel
        }
    }

    /// Les clics traversent les vignettes.
    final class PassiveWebView: WKWebView {
        var passive = false
        override func hitTest(_ point: NSPoint) -> NSView? { passive ? nil : super.hitTest(point) }
        /// Un aperçu ne prend jamais un dépôt : un fichier glissé dessus va au panneau qui le contient (pièce jointe).
        override func registerForDraggedTypes(_ newTypes: [NSPasteboard.PasteboardType]) {}
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> PassiveWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        let web = PassiveWebView(frame: .zero, configuration: configuration)
        web.unregisterDraggedTypes()
        web.navigationDelegate = context.coordinator
        web.passive = centered
        return web
    }

    func updateNSView(_ web: PassiveWebView, context: Context) {
        context.coordinator.onElement = onElement
        context.coordinator.onSize = onSize
        // Une signature qui peint son papier est montrée au ras, sans marge autour.
        let hugs = onSize != nil && paper != "#ffffff"
        context.coordinator.margin = hugs ? 0 : 14
        web.underPageBackgroundColor = NSColor(hexString: paper) ?? .white
        web.pageZoom = zoom
        let layout = centered ? "display:flex;align-items:center;justify-content:center;min-height:100vh;margin:0" : "margin:\(hugs ? 0 : 14)px"
        // La politique de sécurité interdit tout chargement : seules les images incorporées s'affichent.
        let page = "<!doctype html><meta charset=\"utf-8\"><meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; img-src data:; style-src 'unsafe-inline'\">"
            + "<body style=\"background:\(paper);\(layout)\"><div style=\"display:\(hugs ? "inline-block" : "block")\">\(html)</div></body>"
        guard page != context.coordinator.shown else { return }
        context.coordinator.shown = page
        web.loadHTMLString(page, baseURL: nil)
    }
}

/// Choix d'un fichier (l'appli est dans le bac à sable : seul le fichier désigné est lu).
@MainActor
func chooseSignatureFile(_ types: [UTType], message: String) -> URL? {
    let panel = NSOpenPanel()
    panel.message = message
    panel.allowedContentTypes = types
    return panel.runModal() == .OK ? panel.url : nil
}

struct FieldLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(Theme.font(11, .semibold)).foregroundStyle(Theme.textMuted).padding(.top, 12).padding(.bottom, 6)
    }
}

struct LabeledField: View {
    let label: String
    @Binding var text: String
    var fill: Color = Theme.control
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(Theme.font(11)).foregroundStyle(Theme.textMuted)
            TextField("", text: $text)
                .modifier(CapsuleField(height: 30, fill: fill, focused: focused))
                .focused($focused)
                .accessibilityLabel(label)
        }
    }
}

/// Feuille flottante centrée sur la fenêtre.
struct SignatureSheet<Content: View>: View {
    let title: String
    let subtitle: String
    let width: CGFloat
    let onClose: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            Theme.scrim.contentShape(Rectangle())
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(Theme.font(16, .bold)).foregroundStyle(Theme.textStrong)
                Text(branded: subtitle).font(Theme.font(12.5)).foregroundStyle(Theme.textMuted)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 4).padding(.bottom, 14)
                content
            }
            .padding(20)
            .frame(width: width)
            .floatingSurface()
        }
        .onExitCommand(perform: onClose)
        .accessibilityAddTraits(.isModal)
    }
}

struct SmallCheck: View {
    let on: Bool
    var body: some View {
        Image(systemName: "checkmark")
            .font(Theme.font(10, .bold))
            .foregroundStyle(on ? Color.white : .clear)
            .frame(width: 16, height: 16)
            .rounded(on ? Theme.accent : Theme.control, radius: 4)
            .accessibilityHidden(true)
    }
}

/// Pastilles à choix unique, sur plusieurs lignes.
struct Chips<Option: Hashable>: View {
    let options: [Option]
    let selection: Option?
    let label: (Option) -> String
    var minimum: CGFloat = 86
    let onSelect: (Option) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum), spacing: 5)], alignment: .leading, spacing: 5) {
            ForEach(options, id: \.self) { option in
                let on = option == selection
                Button { onSelect(option) } label: {
                    Text(label(option)).font(Theme.font(12)).lineLimit(1).minimumScaleFactor(0.85)
                        .foregroundStyle(on ? Color.white : Theme.textStrong)
                        .frame(maxWidth: .infinity).frame(height: 30)
                        .rounded(on ? Theme.accent : Theme.control, radius: Theme.R.button)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

struct ShapeChoice: View {
    let selection: PhotoShape
    let onSelect: (PhotoShape) -> Void
    var body: some View {
        Chips(options: PhotoShape.allCases, selection: selection, label: { L("sig.shape.\($0.rawValue)") }, onSelect: onSelect)
    }
}

extension ExtractedSignature.Field {
    var title: String { L("sig.field.\(rawValue)") }
}

extension SignatureLayout {
    var title: String { L("sig.layout.\(rawValue)") }
    var subtitle: String { L("sig.layout.\(rawValue).sub") }
}

extension Color {
    init(signatureHex: String) {
        let value = Int(signatureHex.dropFirst(), radix: 16) ?? 0
        self.init(nsColor: Theme.hex(value))
    }

    var signatureHex: String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .black
        return String(format: "#%02x%02x%02x", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
}
