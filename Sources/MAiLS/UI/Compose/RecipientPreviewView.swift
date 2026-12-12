import MAiLSCore
import SwiftUI

/// Le message tel que le recevra son destinataire (maquette `maquettes/apercu_destinataire.html`) : logiciel au choix, clair ou sombre,
/// avertissements. Rendu par le moteur pur `RecipientPreview`, affiché dans la vue web sans JavaScript ni contenu distant.
struct RecipientPreviewPane: View {
    @Environment(AppModel.self) private var model
    @State private var html = ""
    @State private var warnings: [PreviewWarning] = []
    private var state: ComposeState { model.compose }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Segmented(options: PreviewClient.allCases, selection: state.previewClient, label: Self.name) { state.previewClient = $0 }
                Spacer(minLength: 0)
                Segmented(options: PreviewAppearance.allCases, selection: state.previewAppearance,
                          label: { L($0 == .light ? "compose.preview.light" : "compose.preview.dark") }) { state.previewAppearance = $0 }
            }
            OriginalWebView(html: html, linksEnabled: false)
                .clipShape(RoundedRectangle(cornerRadius: Theme.R.row, style: .continuous))
                .frame(maxHeight: .infinity)
                .accessibilityLabel(L("compose.preview.title"))
            ForEach(Array(warnings.enumerated()), id: \.offset) { _, warning in
                Text(Self.text(for: warning))
                    .font(Theme.font(12)).foregroundStyle(Theme.warning)
                    .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .rounded(Theme.floatingControl, radius: Theme.R.button)
            }
        }
        // Recalculé à chaque frappe, avec un court délai pour ne pas refaire la page à chaque lettre.
        .task(id: Key(draft: state.draft, client: state.previewClient, appearance: state.previewAppearance)) {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, let message = model.previewMessage() else { return }
            let labels = RecipientPreview.Labels(from: L("compose.from"), to: L("reader.to"), subject: L("mailto.subject"),
                                                 attachments: L("compose.preview.attachments"))
            html = RecipientPreview.document(for: message, client: state.previewClient, appearance: state.previewAppearance, labels: labels)
            warnings = RecipientPreview.warnings(for: message, client: state.previewClient)
        }
    }

    private struct Key: Equatable {
        let draft: Draft?
        let client: PreviewClient
        let appearance: PreviewAppearance
    }

    static func name(_ client: PreviewClient) -> String {
        switch client {
        case .apple: "Apple Mail"
        case .gmail: "Gmail"
        case .outlook: "Outlook"
        case .plain: L("compose.preview.plain")
        }
    }

    static func text(for warning: PreviewWarning) -> String {
        switch warning {
        case .heavy(let megabytes): L("compose.preview.warn.heavy", megabytes)
        case .plainOnly: L("compose.preview.warn.plainOnly")
        case .imagesPlacedByClient(let client): L("compose.preview.warn.loose", name(client))
        case .textOnlyClient: L("compose.preview.warn.textOnly")
        }
    }
}
