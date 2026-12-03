import AppKit
import MAiLSCore
import SwiftUI
import UniformTypeIdentifiers

/// Reprendre une signature existante : quatre sources, toujours à la demande.
struct SourcesSheet: View {
    @Environment(AppModel.self) private var app
    @State private var pasting = false
    @State private var pasted = ""
    @State private var analysis: Task<Void, Never>?
    @State private var progress: (done: Int, total: Int) = (0, 0)
    private var analysing: Bool { analysis != nil }
    private var model: SignaturesModel { app.signatures }

    var body: some View {
        SignatureSheet(title: L("sig.sources.title"), subtitle: L("sig.sources.subtitle"), width: 640, onClose: close) {
            row("paperplane", Theme.cyan, "sent", analysing ? L("sig.sources.analysing") : L("sig.sources.sent.button")) { analyseSent() }
            if analysing { progressBar }
            row("envelope", Theme.blue, "mail", L("sig.sources.mail.button")) { readMailFolder() }
            row("doc", Theme.orange, "file", L("sig.sources.file.button")) { readFile() }
            row("square.and.pencil", Theme.indigo, "paste", L("sig.sources.paste.button")) { pasting = true }
            if pasting {
                TextEditor(text: $pasted)
                    .font(Theme.font(12.5)).scrollContentBackground(.hidden)
                    .frame(height: 120).padding(8)
                    .rounded(Theme.control, radius: Theme.R.row)
                    .accessibilityLabel(L("sig.sources.paste.title"))
                HStack {
                    Spacer()
                    Button(L("sig.sources.extract")) {
                        let found = SignatureExtractor.extract(pasted)
                        model.review(found.values.isEmpty ? [] : [(found, 1)])
                    }
                    .buttonStyle(FlatButtonStyle(kind: .primary)).disabled(pasted.isEmpty)
                }
                .padding(.top, 8)
            }
            HStack {
                if let message = model.message { Text(message).font(Theme.font(12)).foregroundStyle(Theme.textMuted) }
                Spacer()
                Button(L("remove.cancel"), action: close).buttonStyle(FlatButtonStyle()).keyboardShortcut(.cancelAction)
            }
            .padding(.top, 12)
        }
        .onAppear { model.message = nil }
        .onDisappear { analysis?.cancel() }
    }

    private func close() {
        model.sheet = nil
        model.message = nil
    }

    private func row(_ symbol: String, _ color: Color, _ key: String, _ button: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Tile(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("sig.sources.\(key).title")).font(Theme.font(13, .semibold)).foregroundStyle(Theme.textStrong)
                Text(L("sig.sources.\(key).detail")).font(Theme.font(12)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button(button, action: action).buttonStyle(FlatButtonStyle()).disabled(analysing)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .frame(minHeight: 56)
        .surface(Theme.card, radius: Theme.R.row)
        .padding(.bottom, 8)
    }

    private var progressBar: some View {
        let fraction = progress.total > 0 ? Double(progress.done) / Double(progress.total) : 0
        return VStack(alignment: .leading, spacing: 5) {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.control)
                    Capsule().fill(Theme.accent).frame(width: geometry.size.width * fraction)
                }
            }
            .frame(height: 6)
            Text(progress.total > 0 ? L("sig.sources.progress", progress.done, progress.total) : L("sig.sources.analysing"))
                .font(Theme.font(11)).foregroundStyle(Theme.textMuted).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
        .padding(.horizontal, 14).padding(.bottom, 10)
    }

    private func analyseSent() {
        progress = (0, 0)
        model.message = nil
        analysis = Task {
            let bodies = await app.recentSentBodies(limit: 40) { progress = ($0, $1) }
            analysis = nil
            guard !Task.isCancelled, model.sheet == .sources else { return }
            model.review(SignatureExtractor.variants(in: bodies))
        }
    }

    private func readMailFolder() {
        let panel = NSOpenPanel()
        panel.message = L("sig.sources.mail.panel")
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.showsHiddenFiles = true
        if let home = getpwuid(getuid())?.pointee.pw_dir {
            panel.directoryURL = URL(fileURLWithPath: String(cString: home)).appendingPathComponent("Library/Mail/V10/MailData/Signatures")
        }
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let found = files.filter { $0.pathExtension == "mailsignature" }.prefix(20).compactMap { url -> (ExtractedSignature, Int)? in
            guard let data = try? Data(contentsOf: url), let signature = SignatureExtractor.read(file: data, extension: url.pathExtension) else { return nil }
            return (signature, 0)
        }
        model.review(Array(found.prefix(4)))
    }

    private func readFile() {
        let types = ["mailsignature", "eml", "vcf", "html", "htm", "txt"].compactMap { UTType(filenameExtension: $0) }
        guard let url = chooseSignatureFile(types, message: L("sig.sources.file.detail")), let data = try? Data(contentsOf: url) else { return }
        model.review(SignatureExtractor.read(file: data, extension: url.pathExtension).map { [($0, 0)] } ?? [])
    }
}

/// Vérifier les informations extraites avant de créer la signature.
struct ReviewSheet: View {
    @Environment(AppModel.self) private var app
    @State private var variant = 0
    @State private var kept: Set<ExtractedSignature.Field> = []
    private var model: SignaturesModel { app.signatures }

    private var current: ExtractedSignature { model.found.indices.contains(variant) ? model.found[variant].signature : ExtractedSignature() }

    var body: some View {
        SignatureSheet(title: L("sig.review.title"), subtitle: L("sig.review.subtitle"), width: 900, onClose: { model.sheet = nil }) {
            if model.found.count > 1 {
                Segmented(options: Array(model.found.indices), selection: variant, label: { label($0) }) { variant = $0; reset() }
                    .padding(.bottom, 12)
            }
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("sig.review.original")).font(Theme.font(11, .semibold)).foregroundStyle(Theme.textMuted)
                    ScrollView {
                        Text(current.source).font(Theme.font(12.5)).foregroundStyle(Color(signatureHex: "#222222"))
                            .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled).padding(16)
                    }
                    .frame(height: 340)
                    .rounded(.white, radius: Theme.R.row)
                }
                ScrollView {
                    VStack(spacing: 5) {
                        ForEach(ExtractedSignature.Field.allCases, id: \.self) { field in
                            if let value = current.values[field] { row(field, value) }
                        }
                        ForEach(current.networks) { link in
                            line(link.network.title, link.url, doubtful: false, on: true)
                        }
                    }
                }
                .frame(height: 362)
            }
            HStack(spacing: 8) {
                Spacer()
                Button(L("sig.review.back")) { model.sheet = .sources }.buttonStyle(FlatButtonStyle())
                Button(L("sig.review.create")) { model.createFromReview(current, keeping: kept) }
                    .buttonStyle(FlatButtonStyle(kind: .primary)).keyboardShortcut(.defaultAction)
            }
            .padding(.top, 14)
        }
        .onAppear(perform: reset)
    }

    private func label(_ index: Int) -> String {
        let count = model.found.indices.contains(index) ? model.found[index].count : 0
        if count == 0 { return L("sig.review.variant", index + 1) }
        return index == 0 ? L("sig.review.mostUsed", count) : L("sig.review.variantCount", index + 1, count)
    }

    /// La mention légale reste décochée : à reprendre en connaissance de cause.
    private func reset() { kept = Set(current.values.keys).subtracting([.legal]) }

    private func row(_ field: ExtractedSignature.Field, _ value: ExtractedSignature.Value) -> some View {
        Button {
            if kept.contains(field) { kept.remove(field) } else { kept.insert(field) }
        } label: {
            line(field.title, value.text, doubtful: value.doubtful, on: kept.contains(field))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(kept.contains(field) ? .isSelected : [])
    }

    private func line(_ label: String, _ value: String, doubtful: Bool, on: Bool) -> some View {
        HStack(spacing: 10) {
            Text(label).font(Theme.font(11)).foregroundStyle(Theme.textMuted).frame(width: 114, alignment: .leading)
            Text(value).font(Theme.font(12.5)).foregroundStyle(Theme.textStrong).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 0)
            if doubtful { Pill(text: L("filter.import.verify"), color: Theme.warning) }
            SmallCheck(on: on)
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .surface(Theme.card, radius: Theme.R.button)
        .contentShape(Rectangle())
    }
}
