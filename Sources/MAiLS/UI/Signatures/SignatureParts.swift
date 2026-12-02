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

    final class Coordinator: NSObject, WKNavigationDelegate {
        var shown = ""
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            action.navigationType == .other ? .allow : .cancel
        }
    }

    /// Les clics traversent les vignettes.
    final class PassiveWebView: WKWebView {
        var passive = false
        override func hitTest(_ point: NSPoint) -> NSView? { passive ? nil : super.hitTest(point) }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> PassiveWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        let web = PassiveWebView(frame: .zero, configuration: configuration)
        web.navigationDelegate = context.coordinator
        web.underPageBackgroundColor = .white
        web.passive = centered
        return web
    }

    func updateNSView(_ web: PassiveWebView, context: Context) {
        web.pageZoom = zoom
        let layout = centered ? "display:flex;align-items:center;justify-content:center;min-height:100vh;margin:0" : "margin:14px"
        // La politique de sécurité interdit tout chargement : seules les images incorporées s'affichent.
        let page = "<!doctype html><meta charset=\"utf-8\"><meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; img-src data:; style-src 'unsafe-inline'\">"
            + "<body style=\"background:#fff;\(layout)\"><div>\(html)</div></body>"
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
