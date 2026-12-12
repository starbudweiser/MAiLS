import AppKit
import SwiftUI
import WebKit
import MAiLSCore

/// Affichage « original » d'un message : HTML déjà nettoyé par `HTMLSanitizer`, dans une vue web **sans JavaScript**, sans stockage,
/// avec **tout chargement distant bloqué** (règle de contenu WebKit) en plus de la politique CSP du document. Un clic sur un lien
/// l'ouvre dans le navigateur, sauf dans un message suspect quand le réglage les coupe.
struct OriginalWebView: NSViewRepresentable {
    let html: String
    /// Faux pour un message suspect : un clic sur un lien reste sans effet.
    var linksEnabled = true
    /// Teinte posée à l'écran sur les fonds blancs (« #rrggbb »), ou rien pour le blanc d'origine.
    var paper: String?
    /// « Citer et répondre » : une bulle sous la sélection faite à la souris ; `nil`, pas de bulle.
    var onQuote: ((String) -> Void)?
    /// Clic sur un aperçu de pièce jointe (lien `mails-att://<rang>`).
    var onAttachment: ((Int) -> Void)?
    /// Clic sur « Enregistrer » sous un aperçu (lien `mails-att://<rang>/save`).
    var onSaveAttachment: ((Int) -> Void)?
    /// Aperçus des pièces jointes servis par `mails-thumb://<hôte>`, par hôte.
    var images: [String: Data] = [:]
    /// Appelé si l'affichage sûr est impossible (règle de blocage refusée par WebKit) : on n'affiche alors rien d'autre qu'un message.
    var onFailure: @MainActor (String) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.isFraudulentWebsiteWarningEnabled = true
        configuration.setURLSchemeHandler(context.coordinator.thumbs, forURLScheme: AttachmentPreviewHTML.imageScheme)
        let web = SelectingWebView(frame: .zero, configuration: configuration)
        web.navigationDelegate = context.coordinator
        web.setValue(false, forKey: "drawsBackground")
        context.coordinator.web = web
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        context.coordinator.onFailure = onFailure
        context.coordinator.linksEnabled = linksEnabled
        context.coordinator.onAttachment = onAttachment
        context.coordinator.onSaveAttachment = onSaveAttachment
        context.coordinator.thumbs.images = images
        (web as? SelectingWebView)?.onQuote = onQuote
        // Fond papier à l'écran seulement : le message, l'impression et le PDF gardent leur blanc.
        context.coordinator.show(paper.map { PaperTint.apply(html, paper: $0) } ?? html)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        weak var web: WKWebView?
        var onFailure: @MainActor (String) -> Void = { _ in }
        var linksEnabled = true
        var onAttachment: ((Int) -> Void)?
        var onSaveAttachment: ((Int) -> Void)?
        let thumbs = ThumbSchemeHandler()
        private var pendingHTML: String?
        private var shownHTML: String?
        private var ruleListReady = false
        private var compiling = false

        /// Le moteur de règles de WebKit n'accepte pas les alternatives `(a|b)` dans les expressions : une règle par schéma.
        private static let rules = """
            [{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}},
             {"trigger":{"url-filter":"^wss?://"},"action":{"type":"block"}},
             {"trigger":{"url-filter":"^ftp://"},"action":{"type":"block"}},
             {"trigger":{"url-filter":"^//"},"action":{"type":"block"}}]
            """

        func show(_ html: String) {
            guard html != shownHTML else { return }
            pendingHTML = html
            guard ruleListReady else { compileRules(); return }
            load()
        }

        private func load() {
            guard let web, let html = pendingHTML else { return }
            pendingHTML = nil
            shownHTML = html
            web.loadHTMLString(html, baseURL: nil)
        }

        /// Rien ne se charge avant que la règle de blocage soit en place.
        private func compileRules() {
            guard !compiling else { return }
            compiling = true
            WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "mails-no-remote", encodedContentRuleList: Self.rules) { [weak self] list, error in
                Task { @MainActor in
                    guard let self else { return }
                    self.compiling = false
                    if list == nil { self.onFailure(error.map { String(describing: $0) } ?? L("err.blockrule")) }
                    if let list { self.web?.configuration.userContentController.add(list) }
                    self.ruleListReady = list != nil  // sans règle de blocage, on n'affiche rien
                    if self.ruleListReady { self.load() }
                }
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
                if url.scheme == AttachmentPreviewHTML.scheme, let position = url.host.flatMap(Int.init) {
                    if url.path == "/save" { onSaveAttachment?(position) } else { onAttachment?(position) }
                    return .cancel
                }
                if linksEnabled { open(url) }
                return .cancel
            }
            // Seul le document injecté peut se charger.
            if navigationAction.request.url?.absoluteString == "about:blank" || navigationAction.navigationType == .other { return .allow }
            return .cancel
        }

        private func open(_ url: URL) {
            guard let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) else { return }
            NSWorkspace.shared.open(url)
        }
    }
}

/// Sert les aperçus de pièces jointes rendus par l'appli ; rien d'autre ne passe par ce schéma.
@MainActor
final class ThumbSchemeHandler: NSObject, WKURLSchemeHandler {
    var images: [String: Data] = [:]

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url, let host = url.host?.lowercased(), let data = images[host] else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        task.didReceive(URLResponse(url: url, mimeType: "image/png", expectedContentLength: data.count, textEncodingName: nil))
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}

/// Vue web qui propose « Citer et répondre » sous la sélection faite à la souris. La bulle est une sous-vue AppKit (une
/// surcouche SwiftUI ne recevrait pas le clic) ; le script qui lit la sélection vient de l'appli, dans son propre monde,
/// le JavaScript du message reste coupé.
final class SelectingWebView: WKWebView {
    var onQuote: ((String) -> Void)? { didSet { if onQuote == nil { bubble.hide() } } }
    private let bubble = QuoteBubbleHost()

    override func mouseDown(with event: NSEvent) {
        bubble.hide()
        super.mouseDown(with: event)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { bubble.hide() }
        super.viewWillMove(toWindow: newWindow)
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        guard onQuote != nil else { return }
        let local = convert(event.locationInWindow, from: nil)
        evaluateJavaScript("String(window.getSelection())", in: nil, in: .defaultClient) { [weak self] result in
            let text = ((try? result.get()) as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard let self, !text.isEmpty else { return }
            self.bubble.show(in: self, at: local) { [weak self] in self?.onQuote?(text) }
        }
    }
}
