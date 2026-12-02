import AppKit
import MAiLSCore
import SwiftUI
import UniformTypeIdentifiers

/// Apprendre d'un exemple : image, fichier, code, page web (à la demande, en HTTPS) ou message ouvert.
struct LearnSheet: View {
    private enum Source: String, CaseIterable { case image, file, code, web, message }

    @Environment(AppModel.self) private var app
    @State private var source = Source.image
    @State private var text = ""
    @State private var image: NSImage?
    @State private var example = ""
    @State private var candidates: [(html: String, preview: String)] = []
    @State private var chosen = 0
    @State private var learned: LearnedStyle?
    @State private var name = ""
    @State private var useColors = true
    @State private var useFont = true
    @State private var status: String?
    @State private var task: Task<Void, Never>?
    private var model: SignaturesModel { app.signatures }

    var body: some View {
        SignatureSheet(title: L("sig.learn.title"), subtitle: L("sig.learn.subtitle"), width: 900, onClose: close) {
            Segmented(options: Source.allCases, selection: source, label: { L("sig.learn.source.\($0.rawValue)") }) { select($0) }
                .padding(.bottom, 12)
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    input
                    exampleView
                    Text(L("sig.learn.note")).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
                }
                .frame(width: 520)
                understood
            }
            HStack(spacing: 8) {
                Text(status ?? L("sig.learn.approximate")).font(Theme.font(12)).foregroundStyle(Theme.textMuted).lineLimit(2)
                Spacer()
                Button(L("remove.cancel"), action: close).buttonStyle(FlatButtonStyle()).keyboardShortcut(.cancelAction)
                Button(L("sig.learn.create"), action: create).buttonStyle(FlatButtonStyle(kind: .primary)).disabled(learned == nil)
            }
            .padding(.top, 14)
        }
        .onDisappear { task?.cancel() }
    }

    private func close() {
        task?.cancel()
        model.sheet = nil
    }

    private func select(_ new: Source) {
        task?.cancel()
        source = new
        text = ""
        image = nil
        example = ""
        candidates = []
        learned = nil
        status = nil
        if new == .message {
            if case .ready(let message, _) = app.reader, message.hasHTML { study(page: message.originalHTML) }
            else { status = L("sig.learn.noMessage") }
        }
    }

    @ViewBuilder private var input: some View {
        switch source {
        case .image:
            Button(L("sig.learn.chooseImage")) { chooseImage() }.buttonStyle(FlatButtonStyle())
        case .file:
            Button(L("sig.sources.file.button")) { chooseFile() }.buttonStyle(FlatButtonStyle())
        case .code:
            TextEditor(text: $text)
                .font(.system(size: 11, design: .monospaced)).scrollContentBackground(.hidden)
                .frame(height: 80).padding(6).rounded(Theme.control, radius: Theme.R.row)
                .accessibilityLabel(L("sig.learn.source.code"))
                .onChange(of: text) { study(page: text) }
        case .web:
            HStack(spacing: 8) {
                TextField("https://", text: $text)
                    .modifier(CapsuleField(height: 34, focused: false))
                    .onSubmit(fetch)
                Button(L("sig.learn.fetch"), action: fetch).buttonStyle(FlatButtonStyle())
            }
        case .message:
            EmptyView()
        }
        if candidates.count > 1 {
            Picker(L("sig.learn.pick"), selection: $chosen) {
                ForEach(candidates.indices, id: \.self) { Text(candidates[$0].preview).lineLimit(1).tag($0) }
            }
            .onChange(of: chosen) { if candidates.indices.contains(chosen) { analyse(candidates[chosen].html) } }
        }
    }

    private var exampleView: some View {
        Group {
            if let image { Image(nsImage: image).resizable().scaledToFit().padding(8) }
            else { SignatureWebView(html: example) }
        }
        .frame(width: 520, height: 280)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: Theme.R.row, style: .continuous))
    }

    private var understood: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("sig.learn.understood")).font(Theme.font(11, .semibold)).foregroundStyle(Theme.textMuted)
            if let learned {
                fact(L("sig.style.layout"), learned.recipe.layout.title)
                Button { useColors.toggle() } label: {
                    HStack(spacing: 10) {
                        factLabel(L("sig.learn.colors"))
                        ForEach(learned.colors, id: \.self) { Circle().fill(Color(signatureHex: $0)).frame(width: 18, height: 18) }
                        if learned.colors.isEmpty { Text(L("sig.learn.none")).font(Theme.font(12)).foregroundStyle(Theme.textStrong) }
                        Spacer(minLength: 0)
                        SmallCheck(on: useColors && !learned.colors.isEmpty)
                    }
                    .modifier(FactChrome())
                }
                .buttonStyle(.plain)
                Button { useFont.toggle() } label: {
                    HStack(spacing: 10) {
                        factLabel(L("sig.style.font"))
                        Text(learned.recipe.serif ? L("sig.style.serif") : L("sig.style.sans")).font(Theme.font(12)).foregroundStyle(Theme.textStrong)
                        Spacer(minLength: 0)
                        SmallCheck(on: useFont)
                    }
                    .modifier(FactChrome())
                }
                .buttonStyle(.plain)
                fact(L("sig.group.photo"), learned.hasPhoto ? L("sig.learn.yes") : L("sig.learn.none"))
                fact(L("sig.tab.networks"), learned.hasNetworks ? L("sig.learn.yes") : L("sig.learn.none"))
                fact(L("sig.group.banner"), learned.hasBanner ? L("sig.learn.yes") : L("sig.learn.none"))
                LabeledField(label: L("sig.learn.name"), text: $name).padding(.top, 6)
            } else {
                Text(L("sig.learn.waiting")).font(Theme.font(12)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func factLabel(_ text: String) -> some View {
        Text(text).font(Theme.font(11)).foregroundStyle(Theme.textMuted).frame(width: 84, alignment: .leading)
    }

    private func fact(_ label: String, _ value: String) -> some View {
        HStack(spacing: 10) {
            factLabel(label)
            Text(value).font(Theme.font(12)).foregroundStyle(Theme.textStrong).lineLimit(1)
            Spacer(minLength: 0)
        }
        .modifier(FactChrome())
    }

    private struct FactChrome: ViewModifier {
        func body(content: Content) -> some View {
            content.padding(.horizontal, 10).frame(height: 38).surface(Theme.card, radius: Theme.R.button).contentShape(Rectangle())
        }
    }

    private func chooseImage() {
        guard let url = chooseSignatureFile([.image], message: L("sig.learn.chooseImage")), let data = try? Data(contentsOf: url) else { return }
        image = NSImage(data: data)
        found(SignatureLearner.learn(image: data))
    }

    private func chooseFile() {
        let types = ["html", "htm", "eml", "mailsignature"].compactMap { UTType(filenameExtension: $0) }
        guard let url = chooseSignatureFile(types, message: L("sig.sources.file.button")), let data = try? Data(contentsOf: url) else { return }
        let ext = url.pathExtension.lowercased()
        let page = ext == "html" || ext == "htm"
            ? String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
            : MIMEParser.parse([UInt8](data)).html
        study(page: page)
    }

    /// Dans une page entière, on désigne d'abord le bloc à étudier.
    private func study(page: String) {
        candidates = SignatureLearner.candidates(in: page)
        chosen = 0
        analyse(candidates.first?.html ?? (page.count < 20_000 ? page : ""))
    }

    private func analyse(_ html: String) {
        // L'aperçu de l'exemple passe par le même nettoyage que les messages.
        example = html.isEmpty ? "" : HTMLSanitizer.sanitize(html).html
        found(html.isEmpty ? nil : SignatureLearner.learn(html: html))
    }

    private func found(_ style: LearnedStyle?) {
        learned = style
        status = style == nil ? L("sig.learn.nothing") : nil
        if style != nil, name.isEmpty { name = L("sig.learn.defaultName", model.recipes.count + 1) }
    }

    private func fetch() {
        let address = text.trimmingCharacters(in: .whitespaces)
        guard let url = URL(string: address), url.scheme?.lowercased() == "https", url.host() != nil else {
            status = L("sig.learn.httpsOnly")
            return
        }
        status = L("sig.sources.analysing")
        task?.cancel()
        task = Task {
            let page = await Self.download(url)
            guard !Task.isCancelled else { return }
            if let page { study(page: page) } else { status = L("sig.learn.fetchFailed") }
        }
    }

    /// Une page, sans témoins ni cache, 3 Mo au plus.
    private static func download(_ url: URL) async -> String? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 20
        configuration.httpShouldSetCookies = false
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        guard let (bytes, response) = try? await session.bytes(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200, response.url?.scheme == "https" else { return nil }
        var data = Data()
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count > 3_000_000 { return nil }
            }
        } catch {
            return nil
        }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }

    private func create() {
        guard let learned else { return }
        var recipe = learned.recipe
        let plain = StyleRecipe(layout: recipe.layout)
        if !useColors { recipe.accent = plain.accent; recipe.secondary = plain.secondary }
        if !useFont { recipe.serif = plain.serif }
        let clean = name.trimmingCharacters(in: .whitespaces)
        model.add(LearnedRecipe(name: clean.isEmpty ? recipe.layout.title : clean, source: source.rawValue, recipe: recipe))
        model.sheet = nil
    }
}
