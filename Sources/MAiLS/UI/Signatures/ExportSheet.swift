import AppKit
import MAiLSCore
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// Export d'une signature vers un autre logiciel (maquette `maquettes/signatures_export.html`).
/// MAiLS copie ou écrit des fichiers : il ne touche à aucun réglage des autres logiciels.
struct ExportSheet: View {
    @Environment(AppModel.self) private var app
    @State private var target = SignatureExport.Target.appleMail
    private var model: SignaturesModel { app.signatures }
    private var name: String { model.draft?.name ?? "" }
    private var paper: String { model.draft.map { SignatureRenderer.previewPaper($0.content) } ?? "#ffffff" }

    var body: some View {
        SignatureSheet(title: L("sig.export.title", name), subtitle: L("sig.export.subtitle"), width: 760, onClose: close) {
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 2) { ForEach(SignatureExport.Target.allCases) { row($0) } }.frame(width: 220)
                pane
            }
            HStack(spacing: 10) {
                Text(model.message ?? L("sig.export.footer")).font(Theme.font(11)).foregroundStyle(Theme.textMuted).lineLimit(2)
                Spacer(minLength: 0)
                Button(L("sig.export.close"), action: close).buttonStyle(FlatButtonStyle()).keyboardShortcut(.cancelAction)
            }
            .padding(.top, 14)
        }
    }

    private func close() {
        model.message = nil
        model.sheet = nil
    }

    private func look(_ target: SignatureExport.Target) -> (symbol: String, color: Color) {
        switch target {
        case .appleMail: ("envelope", Theme.blue)
        case .gmail: ("cloud", Theme.red)
        case .outlook: ("briefcase", Theme.indigo)
        case .thunderbird: ("bird", Theme.palette[0])
        case .iphone: ("iphone", Theme.cyan)
        case .files: ("doc", Theme.orange)
        }
    }

    private func row(_ item: SignatureExport.Target) -> some View {
        Button {
            target = item
            model.message = nil
        } label: {
            HStack(spacing: 10) {
                Tile(symbol: look(item).symbol, color: look(item).color, size: 26)
                Text(L("sig.export.\(item.rawValue)")).font(Theme.font(13, item == target ? .semibold : .regular))
                    .foregroundStyle(item == target ? Theme.textStrong : Theme.text)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).frame(height: Theme.M.doubleRow)
            .rounded(item == target ? Theme.selected : .clear, radius: Theme.R.row)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(item == target ? .isSelected : [])
    }

    private var pane: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("sig.export.\(target.rawValue)")).font(Theme.font(13, .bold)).foregroundStyle(Theme.textStrong)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(1...(target == .files ? 2 : 3), id: \.self) { step in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(step).").font(Theme.font(12.5)).foregroundStyle(Theme.textMuted)
                        Text(branded: L("sig.export.\(target.rawValue).step\(step)")).font(Theme.font(12.5)).foregroundStyle(Theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.vertical, 10)
            Text(branded: L("sig.export.\(target.rawValue).note")).font(Theme.font(11)).foregroundStyle(Theme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            actions
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 372, maxHeight: 372, alignment: .topLeading)
        .rounded(Theme.field, radius: Theme.R.row)
    }

    @ViewBuilder private var actions: some View {
        HStack(spacing: 8) {
            switch target {
            case .appleMail:
                primary("sig.export.copy") { model.copy() }
                secondary("sig.export.html") { saveHTML("html") }
            case .gmail:
                primary("sig.export.copy") { model.copy() }
                secondary("sig.export.images", saveImages)
            case .outlook:
                primary("sig.export.copy") { model.copy() }
                secondary("sig.export.htm") { saveHTML("htm") }
            case .thunderbird:
                primary("sig.export.html") { saveHTML("html") }
            case .iphone:
                primary("sig.export.send", send).disabled(app.accounts.isEmpty || app.compose.isOpen)
            case .files:
                primary("sig.export.fileHtml") { saveHTML("html") }
                secondary("sig.export.filePng", savePNG)
                secondary("sig.export.fileText", saveText)
                secondary("sig.export.all", saveAll)
            }
        }
    }

    private func primary(_ key: String, _ action: @escaping () -> Void) -> some View {
        Button(L(key), action: action).buttonStyle(FlatButtonStyle(kind: .primary))
    }

    private func secondary(_ key: String, _ action: @escaping () -> Void) -> some View {
        Button(L(key), action: action).buttonStyle(FlatButtonStyle())
    }

    // MARK: Fichiers (seuls ceux que l'utilisateur désigne sont écrits)

    private func destination(_ ext: String, _ type: UTType) -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.allowsOtherFileTypes = true
        panel.nameFieldStringValue = SignatureExport.fileName(name) + "." + ext
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func folder() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = L("sig.export.choose")
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func report(_ work: () throws -> Void) {
        do {
            try work()
            model.message = L("sig.export.saved")
        } catch {
            model.message = L("sig.export.failed", error.localizedDescription)
        }
    }

    private func saveHTML(_ ext: String) {
        guard let rendered = model.rendered, let url = destination(ext, .html) else { return }
        report { try Data(SignatureExport.document(rendered).utf8).write(to: url, options: .atomic) }
    }

    private func saveText() {
        guard let rendered = model.rendered, let url = destination("txt", .plainText) else { return }
        report { try Data(rendered.text.utf8).write(to: url, options: .atomic) }
    }

    private func savePNG() {
        guard let rendered = model.rendered, let url = destination("png", .png) else { return }
        Task {
            do {
                let data = try await SignatureSnapshot().png(rendered.selfContainedHTML, paper: paper)
                report { try data.write(to: url, options: .atomic) }
            } catch {
                model.message = L("sig.export.failed", error.localizedDescription)
            }
        }
    }

    /// Un sous-dossier au nom neuf : rien d'existant n'est écrasé.
    private func fresh(in parent: URL) throws -> URL {
        let base = SignatureExport.fileName(name)
        var url = parent.appendingPathComponent(base, isDirectory: true)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = parent.appendingPathComponent("\(base) \(n)", isDirectory: true)
            n += 1
        }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    private func write(_ images: [(name: String, data: Data)], to folder: URL) throws {
        for image in images { try image.data.write(to: folder.appendingPathComponent(image.name), options: .atomic) }
    }

    private func saveImages() {
        guard let rendered = model.rendered, let parent = folder() else { return }
        report { try write(SignatureExport.images(rendered), to: fresh(in: parent)) }
    }

    private func saveAll() {
        guard let rendered = model.rendered, let parent = folder() else { return }
        let base = SignatureExport.fileName(name)
        Task {
            do {
                let png = try await SignatureSnapshot().png(rendered.selfContainedHTML, paper: paper)
                report {
                    let out = try fresh(in: parent)
                    try Data(SignatureExport.document(rendered).utf8).write(to: out.appendingPathComponent(base + ".html"), options: .atomic)
                    try Data(rendered.text.utf8).write(to: out.appendingPathComponent(base + ".txt"), options: .atomic)
                    try png.write(to: out.appendingPathComponent(base + ".png"), options: .atomic)
                    try write(SignatureExport.images(rendered), to: out)
                }
            } catch {
                model.message = L("sig.export.failed", error.localizedDescription)
            }
        }
    }

    // MARK: iPhone : un brouillon à sa propre adresse, avec cette signature

    private func send() {
        guard let draft = model.draft, let address = app.account?.emailAddress else { return }
        Task {
            if model.isDirty { await model.save() }
            model.message = nil
            model.sheet = nil
            app.closeSignatures()
            app.writeMessage(to: address, subject: L("sig.export.mailSubject", draft.name), signature: draft.id)
        }
    }
}

/// Image PNG d'une signature : rendue hors écran, sans script ni contenu distant.
@MainActor
final class SignatureSnapshot: NSObject, WKNavigationDelegate {
    private var loaded: CheckedContinuation<Void, Error>?

    /// `paper` : fond de la signature ; si elle en peint un, l'image est prise au ras, sans cadre blanc.
    func png(_ html: String, paper: String) async throws -> Data {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        web.navigationDelegate = self
        // Double définition, pour une image nette.
        let zoom = 2.0
        web.pageZoom = zoom
        web.setFrameSize(NSSize(width: 800 * zoom, height: 600 * zoom))
        let page = "<!doctype html><meta charset=\"utf-8\"><meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; img-src data:; style-src 'unsafe-inline'\">"
            + "<body style=\"background:\(paper);margin:0\"><div style=\"display:inline-block;padding:\(paper == "#ffffff" ? 8 : 0)px\">\(html)</div></body>"
        try await withCheckedThrowingContinuation { continuation in
            loaded = continuation
            web.loadHTMLString(page, baseURL: nil)
        }
        let value = try await web.evaluateJavaScript("(r => [r.width, r.height])(document.body.firstElementChild.getBoundingClientRect())")
        guard let size = value as? [Double], size.count == 2, size[0] > 0, size[1] > 0 else { throw CocoaError(.fileWriteUnknown) }
        let width = size[0] * zoom, height = size[1] * zoom
        web.setFrameSize(NSSize(width: max(800 * zoom, width), height: height))
        let wanted = WKSnapshotConfiguration()
        wanted.rect = NSRect(x: 0, y: 0, width: width, height: height)
        let image = try await web.takeSnapshot(configuration: wanted)
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let data = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        return data
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded?.resume()
        loaded = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loaded?.resume(throwing: error)
        loaded = nil
    }
}
