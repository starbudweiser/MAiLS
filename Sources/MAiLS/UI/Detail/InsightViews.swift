import MAiLSCore
import SwiftUI
@preconcurrency import Translation

/// « Résumer » et « Traduire », à côté de « Reporter ».
struct InsightButtons: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 8) {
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
            .buttonStyle(FlatButtonStyle(kind: active ? .primary : .secondary, compact: true)).fixedSize()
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

    /// Ligne par ligne : les paragraphes restent à leur place.
    private nonisolated(nonsending) static func translated(_ text: String, with session: TranslationSession) async throws -> String {
        var lines = text.components(separatedBy: "\n")
        for index in lines.indices where !lines[index].trimmingCharacters(in: .whitespaces).isEmpty {
            lines[index] = try await session.translate(lines[index]).targetText
        }
        return lines.joined(separator: "\n")
    }

    func body(content: Content) -> some View {
        content.translationTask(model.translationRequest) { session in
            let uid = model.selectedUID
            do {
                let translated = try await Self.translated(text, with: session)
                if model.selectedUID == uid, model.translation == .working { model.translation = .done(translated) }
            } catch {
                if model.selectedUID == uid, model.translation == .working { model.translation = .failed }
            }
        }
    }
}
