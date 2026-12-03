import AppKit
import MAiLSCore
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// Pilote la page d'aperçu : choix appliqués, puis impression paginée dans un fichier PDF.
@MainActor
final class PDFPage: NSObject, WKNavigationDelegate {
    let web: WKWebView
    var onClick: (String) -> Void = { _ in }
    var onReady: ([String]) -> Void = { _ in }
    var onFailure: (String) -> Void = { _ in }
    private var done: ((Bool) -> Void)?

    override init() {
        let configuration = WKWebViewConfiguration()
        // Les scripts du message restent interdits ; seul celui de MAiLS s'exécute.
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 515, height: 760), configuration: configuration)
        super.init()
        web.configuration.userContentController.add(Relay(self), name: "mx")
        web.navigationDelegate = self
    }

    /// Le contrôleur retient son destinataire : on passe par un relais faible.
    private final class Relay: NSObject, WKScriptMessageHandler {
        weak var page: PDFPage?
        init(_ page: PDFPage) { self.page = page }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            if let kind = message.body as? String { page?.onClick(kind) }
        }
    }

    /// Aucun chargement distant, en plus de la politique du document.
    func load(_ html: String) {
        let rules = """
            [{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}},{"trigger":{"url-filter":"^wss?://"},"action":{"type":"block"}},
             {"trigger":{"url-filter":"^ftp://"},"action":{"type":"block"}},{"trigger":{"url-filter":"^//"},"action":{"type":"block"}}]
            """
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "mails-no-remote", encodedContentRuleList: rules) { [weak self] list, error in
            Task { @MainActor in
                guard let self else { return }
                guard let list else { return self.onFailure(error?.localizedDescription ?? L("err.blockrule")) }
                self.web.configuration.userContentController.add(list)
                self.web.loadHTMLString(html, baseURL: nil)
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.evaluateJavaScript(MessageDocument.script) { [weak self] result, error in
            if let error { self?.onFailure(error.localizedDescription) } else { self?.onReady(result as? [String] ?? []) }
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        action.navigationType == .other ? .allow : .cancel
    }

    func apply(_ excluded: Set<String>, final: Bool = false) {
        let list = excluded.map { "'\($0.filter(\.isLetter))'" }.joined(separator: ",")
        web.evaluateJavaScript("window.mxApply && window.mxApply([\(list)], \(final))")
    }

    func export(to url: URL, paper: NSSize, excluded: Set<String>, completion: @escaping (Bool) -> Void) {
        guard let window = web.window else { return completion(false) }
        apply(excluded, final: true)
        let info = NSPrintInfo(dictionary: [.jobDisposition: NSPrintInfo.JobDisposition.save, .jobSavingURL: url])
        info.paperSize = paper
        info.topMargin = 36
        info.bottomMargin = 36
        info.leftMargin = 30
        info.rightMargin = 30
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        let operation = web.printOperation(with: info)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        operation.view?.frame = web.bounds
        done = { [weak self] success in
            self?.apply(excluded)
            completion(success)
        }
        operation.runModal(for: window, delegate: self, didRun: #selector(printed(_:success:context:)), contextInfo: nil)
    }

    /// ⌘P : le panneau d'impression de macOS, sur la fenêtre.
    func printPages(in window: NSWindow, finished: @escaping () -> Void) {
        let info = NSPrintInfo.shared.copy() as? NSPrintInfo ?? NSPrintInfo()
        info.topMargin = 36
        info.bottomMargin = 36
        info.leftMargin = 30
        info.rightMargin = 30
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isVerticallyCentered = false
        let operation = web.printOperation(with: info)
        operation.view?.frame = web.bounds
        done = { _ in finished() }
        apply([], final: true)
        operation.runModal(for: window, delegate: self, didRun: #selector(printed(_:success:context:)), contextInfo: nil)
    }

    /// macOS appelle cette méthode hors du fil principal : la déclarer isolée à ce fil ferait planter l'application.
    @objc nonisolated private func printed(_ operation: NSPrintOperation, success: Bool, context: UnsafeMutableRawPointer?) {
        Task { @MainActor in
            done?(success)
            done = nil
        }
    }
}

/// Imprimer le message ouvert, mis en page comme l'export PDF.
@MainActor
enum MessagePrinter {
    private static var page: PDFPage?

    static func print(_ model: AppModel) {
        guard page == nil, case .ready(let message, let summary) = model.reader,
              let window = NSApp.keyWindow ?? NSApp.mainWindow else { return }
        let sheet = PDFPage()
        page = sheet
        sheet.onReady = { _ in sheet.printPages(in: window) { page = nil } }
        sheet.onFailure = { _ in page = nil }
        sheet.load(PDFPage.html(message, summary: summary))
    }
}

extension PDFPage {
    static func html(_ message: ReadableMessage, summary: MessageSummary) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(message.headers.sentAt ?? summary.sentAt)).formatted(date: .long, time: .shortened)
        return MessageDocument.html(message, date: date, labels: MessageDocument.Labels(
            from: L("reader.from"), to: L("reader.to"), cc: L("reader.cc"), attachments: L("reader.attachments"), noSubject: L("reader.noSubject")))
    }
}

private struct PDFPreview: NSViewRepresentable {
    let page: PDFPage
    func makeNSView(context: Context) -> WKWebView { page.web }
    func updateNSView(_ web: WKWebView, context: Context) {}
}

/// Panneau intermédiaire avant l'export : on retire ce qui ne doit pas figurer, en décochant ou en cliquant dans la page.
struct PDFExportSheet: View {
    @Environment(AppModel.self) private var model
    @State private var page = PDFPage()
    @State private var present: Set<String> = []
    @State private var excluded: Set<String> = []
    @State private var letter = false
    @State private var ready = false
    @State private var failure: String?

    private static let kinds = ["entete", "dest", "images", "signature", "mentions", "citation", "pj"]

    var body: some View {
        SignatureSheet(title: L("pdf.title"), subtitle: L("pdf.subtitle"), width: 800, onClose: close) {
            HStack(alignment: .top, spacing: 16) {
                PDFPreview(page: page)
                    .frame(width: 440, height: 520)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.R.row, style: .continuous))
                    .overlay { if !ready { Text(failure ?? L("reader.loading")).font(Theme.font(12)).foregroundStyle(Color(signatureHex: "#555555")).padding(20) } }
                VStack(alignment: .leading, spacing: 0) {
                    FieldLabel(L("pdf.content"))
                    ForEach(Self.kinds, id: \.self) { kind in
                        let there = present.contains(kind)
                        Button { toggle(kind) } label: {
                            HStack(spacing: 10) {
                                SmallCheck(on: there && !excluded.contains(kind))
                                Text(L("pdf.kind.\(kind)")).font(Theme.font(13)).foregroundStyle(Theme.textStrong)
                                Spacer(minLength: 0)
                            }
                            .frame(minHeight: 28).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!there)
                        .opacity(there ? 1 : 0.4)
                        .accessibilityAddTraits(there && !excluded.contains(kind) ? .isSelected : [])
                    }
                    FieldLabel(L("pdf.paper"))
                    Segmented(options: [false, true], selection: letter, label: { $0 ? "US Letter" : "A4" }) { letter = $0 }
                    Text(L("pdf.note")).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted).padding(.top, 10)
                        .fixedSize(horizontal: false, vertical: true)
                    if let failure, ready { Text(failure).font(Theme.font(12)).foregroundStyle(Theme.warning).padding(.top, 6) }
                    Spacer(minLength: 12)
                    HStack(spacing: 8) {
                        Spacer()
                        Button(L("remove.cancel"), action: close).buttonStyle(FlatButtonStyle()).keyboardShortcut(.cancelAction)
                        Button(L("pdf.export"), action: export).buttonStyle(FlatButtonStyle(kind: .primary)).keyboardShortcut(.defaultAction).disabled(!ready)
                    }
                }
                .frame(height: 520)
            }
        }
        .task(id: model.selectedUID) { start() }
        .onChange(of: model.readerIsReady) { start() }
    }

    private func start() {
        guard !ready, case .ready(let message, let summary) = model.reader else { return }
        page.onReady = { found in
            present = Set(found)
            ready = true
        }
        page.onClick = { toggle($0) }
        page.onFailure = { failure = $0 }
        page.load(PDFPage.html(message, summary: summary))
    }

    private func toggle(_ kind: String) {
        if excluded.contains(kind) { excluded.remove(kind) } else { excluded.insert(kind) }
        page.apply(excluded)
    }

    private func export() {
        guard case .ready(let message, _) = model.reader else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        let name = message.headers.subject.components(separatedBy: CharacterSet(charactersIn: "/:\\\n\r\t")).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        panel.nameFieldStringValue = (name.isEmpty ? L("reader.noSubject") : String(name.prefix(80))) + ".pdf"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        page.export(to: url, paper: letter ? NSSize(width: 612, height: 792) : NSSize(width: 595, height: 842), excluded: excluded) { success in
            if success {
                model.exported = url
                close()
            } else {
                failure = L("pdf.failed")
            }
        }
    }

    private func close() { model.exporting = false }
}

/// « Fichier enregistré · Afficher dans le Finder ».
struct ExportedToast: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let url = model.exported {
            HStack(spacing: 14) {
                Text(L("pdf.saved", url.lastPathComponent)).font(Theme.font(13)).foregroundStyle(Theme.textStrong).lineLimit(1)
                Button(L("pdf.reveal")) {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                    model.exported = nil
                }
                .buttonStyle(FlatButtonStyle())
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .floatingSurface()
            .padding(.bottom, 20)
            .task(id: url) {
                try? await Task.sleep(for: .seconds(8))
                if !Task.isCancelled { model.exported = nil }
            }
        }
    }
}
