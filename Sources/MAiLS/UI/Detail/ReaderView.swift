import AppKit
import MAiLSCore
import SwiftUI

struct ReaderView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            switch model.reader {
            case .none:
                centered(L("reader.select"))
            case .loading:
                centered(L("reader.loading"))
            case .failed(let message):
                centered(L("reader.error", message), color: Theme.danger)
            case .ready(let message, let summary):
                MessageContent(message: message, summary: summary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func centered(_ text: String, color: Color = Theme.textSubtle) -> some View {
        Text(text).font(Theme.font(13)).foregroundStyle(color).multilineTextAlignment(.center).padding(24)
    }
}

private struct MessageContent: View {
    @Environment(AppModel.self) private var model
    let message: ReadableMessage
    let summary: MessageSummary
    @State private var webFailure: String?

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Theme.separator).frame(height: 0.5)
            if model.readerMode == .original {
                if let failure = webFailure {
                    Text(L("reader.error", failure)).font(Theme.font(13)).foregroundStyle(Theme.danger).padding(24)
                    Spacer()
                } else {
                    // L'e-mail garde son fond blanc (c'est le contenu de l'expéditeur), dans une carte arrondie.
                    OriginalWebView(html: message.originalHTML, linksEnabled: !model.linksDisabled) { webFailure = $0 }
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.R.panel, style: .continuous))
                        .padding(12)
                }
            } else {
                readingBody
            }
        }
    }

    // MARK: En-tête

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                Text(subject).font(Theme.font(18, .bold)).foregroundStyle(Theme.textStrong).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { model.exporting = true } label: { Label(L("pdf.menu"), systemImage: "arrow.down.doc") }
                    .buttonStyle(FlatButtonStyle(compact: true)).fixedSize().help(L("pdf.menu") + " (⇧⌘E)")
            }
            .padding(.bottom, 10)
            HStack(spacing: 8) {
                Button(L("compose.reply")) { model.answer(.reply) }.buttonStyle(FlatButtonStyle(kind: .primary, compact: true))
                Button(L("compose.replyAll")) { model.answer(.replyAll) }.buttonStyle(FlatButtonStyle(compact: true))
                Button(L("compose.forward")) { model.answer(.forward) }.buttonStyle(FlatButtonStyle(compact: true))
            }
            .disabled(!model.canAnswer)
            .padding(.bottom, 10)
            VStack(alignment: .leading, spacing: 4) {
                if let from = message.headers.from { addressLine(L("reader.from"), [from]) }
                if !message.headers.to.isEmpty { addressLine(L("reader.to"), message.headers.to) }
                if !message.headers.cc.isEmpty { addressLine(L("reader.cc"), message.headers.cc) }
                if model.unified != nil, let account = model.account {
                    Text(L("reader.receivedOn", account.label)).font(Theme.font(11)).foregroundStyle(Theme.textMuted)
                }
            }
            HStack(spacing: 12) {
                Text(dateText).font(Theme.font(11)).foregroundStyle(Theme.textSubtle)
                Spacer()
                Segmented(
                    options: [AppModel.ReaderMode.reading, .original], selection: model.readerMode,
                    label: { $0 == .reading ? L("reader.mode.reading") : L("reader.mode.original") },
                    onSelect: { model.readerMode = $0 })
            }
            .padding(.top, 10)
            notices
            FilterNotice()
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var subject: String {
        message.headers.subject.isEmpty ? L("reader.noSubject") : message.headers.subject
    }

    private var dateText: String {
        let epoch = message.headers.sentAt ?? summary.sentAt
        return Date(timeIntervalSince1970: TimeInterval(epoch)).formatted(date: .complete, time: .shortened)
    }

    private func addressLine(_ label: String, _ addresses: [MailAddress]) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(label).foregroundStyle(Theme.textMuted).frame(width: 28, alignment: .leading)
            Text(addresses.map { address in address.name.map { "\($0) <\(address.email)>" } ?? address.email }.joined(separator: ", "))
                .foregroundStyle(Theme.text).textSelection(.enabled).lineLimit(3)
        }
        .font(Theme.font(12))
    }

    @ViewBuilder private var notices: some View {
        let blocked = message.blockedRemoteCount
        let trackers = message.trackingPixelCount
        if blocked > 0 || trackers > 0 || message.truncated {
            HStack(spacing: 8) {
                if blocked > 0 { Pill(text: L("reader.blocked", blocked), color: Theme.warning) }
                if trackers > 0 { Pill(text: L("reader.trackers", trackers), color: Theme.warning) }
                if message.truncated { Pill(text: L("reader.truncated"), color: Theme.warning) }
            }
            .padding(.top, 10)
        }
    }

    // MARK: Mode lecture

    private var readingBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(message.readingText.isEmpty ? L("reader.noText") : message.readingText)
                    .font(Theme.font(15))
                    .foregroundStyle(message.readingText.isEmpty ? Theme.textSubtle : Theme.text)
                    .lineSpacing(5)
                    .textSelection(.enabled)
                    .frame(maxWidth: 600, alignment: .leading)
                if !message.attachments.isEmpty { attachments }
                if !message.links.isEmpty { links }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var attachments: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("reader.attachments")).font(Theme.font(11, .bold)).foregroundStyle(Theme.textMuted)
            ForEach(Array(message.attachments.enumerated()), id: \.offset) { _, a in
                HStack(spacing: 10) {
                    Image(systemName: "paperclip").foregroundStyle(Theme.textMuted).accessibilityHidden(true)
                    Text(a.filename).foregroundStyle(Theme.text).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 8)
                    Text(ByteCountFormatter.string(fromByteCount: Int64(a.size), countStyle: .file)).font(Theme.font(11)).foregroundStyle(Theme.textMuted)
                }
                .font(Theme.font(13))
                .padding(.horizontal, 14)
                .frame(minHeight: 42)
                .rounded(Theme.control, radius: Theme.R.row)
            }
        }
    }

    private var links: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("reader.links")).font(Theme.font(11, .bold)).foregroundStyle(Theme.textMuted)
            ForEach(Array(message.links.enumerated()), id: \.offset) { _, link in
                if model.linksDisabled { DisabledLink(url: link.url) } else { Button {
                    if let url = URL(string: link.url) { NSWorkspace.shared.open(url) }
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        if !link.label.isEmpty, link.label != link.url {
                            Text(link.label).font(Theme.font(13)).foregroundStyle(Theme.text).lineLimit(1)
                        }
                        // L'adresse réelle est toujours visible : jamais un texte qui en cache une autre.
                        Text(link.url).font(Theme.font(12)).foregroundStyle(Theme.accent).lineLimit(2).truncationMode(.middle)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
                    .rounded(Theme.control, radius: Theme.R.row)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                }
            }
        }
    }
}
