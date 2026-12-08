import MAiLSCore
import SwiftUI
@preconcurrency import Translation

/// « Résumer » et « Traduire », à côté de « Reporter ».
struct InsightButtons: View {
    @Environment(AppModel.self) private var model
    var iconOnly = false

    var body: some View {
        HStack(spacing: iconOnly ? 6 : 8) {
            if AppModel.canSummarize {
                button(L("ai.summarize"), "sparkles", active: model.summaryText != .none) { model.summarize() }
            }
            if model.foreignLanguage != nil {
                button(L("ai.translate"), "translate", active: model.translation != .none) { model.translate() }
            }
        }
    }

    private func button(_ title: String, _ symbol: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: symbol) }
            .buttonStyle(FlatButtonStyle(kind: active ? .primary : .secondary, compact: true, iconOnly: iconOnly)).fixedSize()
            .modifier(OptionalHint(text: iconOnly ? title : nil)).accessibilityLabel(title)
    }
}

/// Au-dessus du texte : le résumé et l'avis de traduction.
struct InsightCards: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.summaryText != .none { summary }
        if model.translation != .none { translationNotice }
    }

    private var summary: some View {
        card {
            HStack {
                Text(L("ai.summary")).font(Theme.font(12.5, .bold)).foregroundStyle(Theme.textStrong)
                Spacer()
                Pill(text: L("ai.local.check"), color: Theme.green)
            }
            switch model.summaryText {
            case .done(let text):
                Text(verbatim: text).font(Theme.font(13)).foregroundStyle(Theme.text).lineSpacing(3).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            case .failed: Text(L("ai.summary.failed")).font(Theme.font(12.5)).foregroundStyle(Theme.warning)
            default: Text(L("ai.working")).font(Theme.font(12.5)).foregroundStyle(Theme.textMuted)
            }
        }
    }

    private var translationNotice: some View {
        let name = model.foreignLanguage?.languageCode.flatMap { Locale.current.localizedString(forLanguageCode: $0.identifier) } ?? ""
        return card {
            HStack {
                Group {
                    switch model.translation {
                    case .done: Text(L("ai.translated", name))
                    case .failed: Text(L("ai.translation.failed"))
                    default: Text(L("ai.working"))
                    }
                }
                .font(Theme.font(12.5)).foregroundStyle(Theme.text)
                Spacer()
                Button(L("ai.original")) { model.translation = .none }.buttonStyle(FlatButtonStyle(compact: true))
            }
        }
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6, content: content)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: 600, alignment: .leading)
            .rounded(Theme.sunken, radius: Theme.R.row)
    }
}

/// Fait traduire le texte par macOS quand « Traduire » est demandé.
struct TranslationRunner: ViewModifier {
    @Environment(AppModel.self) private var model
    let text: String
    let html: String

    /// Texte simplifié ligne par ligne et textes de la mise en page, en une seule demande : chaque texte n'est traduit qu'une fois.
    private nonisolated(nonsending) static func translated(_ text: String, html: String, with session: TranslationSession) async throws -> (text: String, html: String) {
        let lines = text.components(separatedBy: "\n")
        var sources: [String] = []
        var index: [String: Int] = [:]
        func add(_ s: String) { if index[s] == nil { index[s] = sources.count; sources.append(s) } }
        lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.forEach(add)
        HTMLTranslation.texts(in: html).forEach(add)
        let requests = sources.enumerated().map { TranslationSession.Request(sourceText: $1, clientIdentifier: String($0)) }
        var result: [String: String] = [:]
        for response in try await session.translations(from: requests) {
            if let id = response.clientIdentifier.flatMap(Int.init), sources.indices.contains(id) { result[sources[id]] = response.targetText }
        }
        let translatedText = lines.map { line in
            let key = line.trimmingCharacters(in: .whitespaces)
            return key.isEmpty ? line : result[key] ?? line
        }.joined(separator: "\n")
        return (translatedText, HTMLTranslation.apply(result, to: html))
    }

    func body(content: Content) -> some View {
        content.translationTask(model.translationRequest) { session in
            let uid = model.selectedUID
            do {
                let translated = try await Self.translated(text, html: html, with: session)
                if model.selectedUID == uid, model.translation == .working {
                    model.translation = .done(translated.text)
                    model.translatedHTML = translated.html
                }
            } catch {
                if model.selectedUID == uid, model.translation == .working { model.translation = .failed }
            }
        }
    }
}
