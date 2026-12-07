import MAiLSCore
import SwiftUI

private func recipients(_ item: OutboxItem) -> String { item.message.to.map { $0.name ?? $0.email }.joined(separator: ", ") }
private func subject(_ item: OutboxItem) -> String { item.message.subject.isEmpty ? L("outbox.noSubject") : item.message.subject }
private func when(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .shortened) }

private func status(_ item: OutboxItem) -> String {
    switch item.state {
    case .waiting: item.scheduled ? L("outbox.state.scheduled", when(item.sendAt)) : L("outbox.state.soon")
    case .sending: L("compose.sending")
    case .missed: L("outbox.state.missed", when(item.sendAt))
    case .interrupted: L("outbox.state.interrupted")
    case .failed(let reason): reason
    case .shelved: L("outbox.state.shelved")
    }
}

/// « Envoi dans N s » : le message attend, on peut encore l'arrêter (maquette, écran 2).
struct SendBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let item = model.countingDown {
            let left = max(0, item.sendAt.timeIntervalSince(model.compose.now))
            let sending = item.state == .sending
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(sending ? L("compose.sending") : L("outbox.countdown", Int(left.rounded(.up))))
                        .font(Theme.font(13, .medium)).foregroundStyle(Theme.textStrong).monospacedDigit()
                    Text(L("outbox.summary", subject(item), recipients(item)))
                        .font(Theme.font(11)).foregroundStyle(Theme.textMuted).lineLimit(1)
                }
                .frame(minWidth: 180, maxWidth: 320, alignment: .leading)
                Button(L("outbox.sendNow")) { model.sendNow(item.id) }.buttonStyle(FlatButtonStyle())
                Button(L("outbox.undo") + "  ⌘Z") { model.reopen(item.id) }
                    .buttonStyle(FlatButtonStyle(kind: .primary))
                    .keyboardShortcut("z", modifiers: .command)
            }
            .disabled(sending)
            .padding(.leading, 16).padding([.trailing, .vertical], 8)
            .overlay(alignment: .bottomLeading) {
                GeometryReader { zone in
                    Rectangle().fill(Theme.accent)
                        .frame(width: zone.size.width * min(1, left / Double(max(1, model.compose.delay))), height: 3)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
                .allowsHitTesting(false)
            }
            .floatingSurface()
            .padding(.bottom, 14)
        }
    }
}

/// La boîte d'envoi, à la place du courrier (maquette, écran 3).
struct OutboxView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmingResend: OutboxItem?
    @State private var confirmingDelete: OutboxItem?

    private var items: [OutboxItem] { model.compose.outbox.sorted { $0.sendAt < $1.sendAt } }
    private var selected: OutboxItem? { items.first { $0.id == model.compose.outboxSelection } ?? items.first }

    var body: some View {
        // Comme la carte du courrier : la taille vient de la fenêtre, jamais du contenu.
        GeometryReader { _ in card }
    }

    private var card: some View {
        HStack(spacing: 0) {
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(items) { item in row(item) }
                }
                .padding(6)
            }
            .frame(width: Theme.M.listDefault)
            Rectangle().fill(Theme.separator).frame(width: 0.5)
            detail.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Theme.R.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.R.panel, style: .continuous)
            .strokeBorder(Theme.separator, lineWidth: 0.5).allowsHitTesting(false))
        .overlay {
            if let item = confirmingResend {
                ConfirmDialog(title: L("outbox.resend.title"), message: L("outbox.resend.message"), confirm: L("outbox.resend.confirm"),
                              cancel: L("remove.cancel"), onConfirm: { confirmingResend = nil; model.sendNow(item.id) },
                              onCancel: { confirmingResend = nil })
            }
            if let item = confirmingDelete {
                ConfirmDialog(title: L("outbox.delete.title"), message: L("outbox.delete.message"), confirm: L("outbox.delete.confirm"),
                              cancel: L("remove.cancel"), onConfirm: { confirmingDelete = nil; model.deleteFromOutbox(item.id) },
                              onCancel: { confirmingDelete = nil })
            }
        }
    }

    private func row(_ item: OutboxItem) -> some View {
        Button { model.compose.outboxSelection = item.id } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(recipients(item)).font(Theme.font(13, .semibold)).lineLimit(1)
                    Spacer()
                    if item.scheduled { Text(when(item.sendAt)).font(Theme.font(11)).foregroundStyle(Theme.textMuted) }
                }
                Text(subject(item)).font(Theme.font(12.5)).lineLimit(1)
                Text(status(item)).font(Theme.font(11)).foregroundStyle(item.state == .waiting ? Theme.textMuted : Theme.warning).lineLimit(1)
            }
            .foregroundStyle(Theme.textStrong)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .rounded(selected?.id == item.id ? Theme.selected : .clear, radius: Theme.R.row)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected?.id == item.id ? .isSelected : [])
    }

    @ViewBuilder private var detail: some View {
        if let item = selected {
            VStack(alignment: .leading, spacing: 0) {
                Text(subject(item)).font(Theme.font(18, .bold)).foregroundStyle(Theme.textStrong).textSelection(.enabled)
                Text(L("outbox.to", recipients(item)) + " · " + status(item))
                    .font(Theme.font(12)).foregroundStyle(Theme.textMuted).padding(.top, 6).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    if item.state != .shelved {
                        Button(L("outbox.sendNow")) {
                            // Après une coupure, renvoyer peut faire un doublon : on le dit d'abord.
                            if item.state == .interrupted { confirmingResend = item } else { model.sendNow(item.id) }
                        }
                        .buttonStyle(FlatButtonStyle(kind: .primary, compact: true))
                    }
                    Button(L("outbox.edit")) { model.reopen(item.id) }.buttonStyle(FlatButtonStyle(compact: true))
                    Button(item.state == .shelved ? L("compose.discard") : L("outbox.cancelSend")) { confirmingDelete = item }
                        .buttonStyle(FlatButtonStyle(compact: true))
                }
                .disabled(item.state == .sending)
                .padding(.top, 12)
                ScrollView {
                    Text(item.message.text).font(Theme.font(13)).lineSpacing(4).foregroundStyle(Theme.text)
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 14)
            }
            .padding(22)
        } else {
            Text(L("outbox.empty")).font(Theme.font(13)).foregroundStyle(Theme.textSubtle).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Réglages › Envoi (maquette, écran 4).
struct SendingSettingsTab: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let compose = model.compose
        VStack(alignment: .leading, spacing: 7) {
            Text(L("settings.send.group")).font(Theme.font(12, .semibold)).foregroundStyle(Theme.textMuted).padding(.horizontal, 8)
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    label("settings.send.delay", "settings.send.delay.detail")
                    Spacer(minLength: 12)
                    Segmented(options: [0, 10, 20, 30], selection: compose.delay,
                              label: { $0 == 0 ? L("settings.send.none") : L("settings.send.seconds", $0) },
                              onSelect: { compose.delay = $0 })
                }
                .padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 46)
                Rectangle().fill(Theme.separator).frame(height: 0.5)
                HStack(spacing: 12) {
                    label("settings.send.reminder", "settings.send.reminder.detail")
                    Spacer(minLength: 12)
                    Toggle(L("settings.send.reminder"), isOn: Binding(get: { compose.remindAttachment }, set: { compose.remindAttachment = $0 }))
                        .labelsHidden().toggleStyle(.switch).tint(ColorStyle.switchTint)
                }
                .padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 46)
                Rectangle().fill(Theme.separator).frame(height: 0.5)
                HStack(spacing: 12) {
                    label("settings.quote", "settings.quote.detail")
                    Spacer(minLength: 12)
                    Segmented(options: QuoteStyle.allCases, selection: quoteStyle, label: { L("settings.quote.\($0.rawValue)") },
                              onSelect: { quoteStyle = $0; ComposeDefaults.quoteStyle = $0 })
                }
                .padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 46)
            }
            .surface(Theme.card, radius: Theme.R.panel)
            // Mise en page (maquette `maquettes/mise_en_page.html`).
            Text(L("settings.format.group")).font(Theme.font(12, .semibold)).foregroundStyle(Theme.textMuted).padding(.horizontal, 8).padding(.top, 8)
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    label("settings.format.floating", "settings.format.floating.detail")
                    Spacer(minLength: 12)
                    Toggle(L("settings.format.floating"), isOn: Binding(get: { floating }, set: { floating = $0; ComposeDefaults.floatingBar = $0 }))
                        .labelsHidden().toggleStyle(.switch).tint(ColorStyle.switchTint)
                }
                .padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 46)
                Rectangle().fill(Theme.separator).frame(height: 0.5)
                HStack(spacing: 12) {
                    label("settings.format.font", "settings.format.font.detail")
                    Spacer(minLength: 12)
                    Picker(L("settings.format.font"), selection: Binding(get: { font }, set: { font = $0; ComposeDefaults.font = $0 })) {
                        ForEach(ComposeDefaults.fonts, id: \.self) { Text(ComposeDefaults.label($0)).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                }
                .padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 46)
                Rectangle().fill(Theme.separator).frame(height: 0.5)
                HStack(spacing: 12) {
                    Text(L("settings.format.size"))
                    Spacer(minLength: 12)
                    Picker(L("settings.format.size"), selection: Binding(get: { size }, set: { size = $0; ComposeDefaults.size = $0 })) {
                        ForEach(ComposeDefaults.sizes, id: \.self) { Text(String(Int($0))).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                }
                .padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 46)
            }
            .surface(Theme.card, radius: Theme.R.panel)
        }
        .padding(.top, 8)
    }

    @State private var floating = ComposeDefaults.floatingBar
    @State private var quoteStyle = ComposeDefaults.quoteStyle
    @State private var font = ComposeDefaults.font
    @State private var size = ComposeDefaults.size

    private func label(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(L(title))
            Text(L(detail)).font(Theme.font(11)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
        }
    }
}
