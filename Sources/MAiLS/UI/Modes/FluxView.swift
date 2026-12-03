import MAiLSCore
import SwiftUI

struct FluxActions: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Text(L("flux.left", model.modes.queue.count)).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted)
        ModeButton(title: L("compose.new"), symbol: "square.and.pencil", key: "C") { model.writeMessage() }
            .disabled(!model.canCompose)
    }
}

/// Un message à la fois : la file à gauche, la carte au milieu, le compte du jour à droite.
struct FluxView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: Theme.M.margin) {
            upcoming
            stage.frame(maxWidth: .infinity, maxHeight: .infinity)
            today
        }
    }

    private var upcoming: some View {
        VStack(alignment: .leading, spacing: 0) {
            title(L("flux.next"))
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(model.modes.queue.prefix(30).enumerated()), id: \.element.id) { index, message in
                        Button { model.fluxPick(message.id) } label: {
                            HStack(spacing: 8) {
                                Avatar(name: message.sender, email: message.fromEmail ?? "", size: 26)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(message.sender).font(Theme.font(12, .bold)).lineLimit(1)
                                    Text(model.subjectText(message.subject)).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 6)
                            .rounded(index == 0 ? Theme.selected : .clear, radius: Theme.R.row)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 10)
        .frame(width: 200)
        .frame(maxHeight: .infinity, alignment: .top)
        .surface(Theme.panel, radius: Theme.R.capsule)
    }

    private var done: Int { model.modes.piles.values.reduce(0, +) }

    private var stage: some View {
        let total = done + model.modes.queue.count
        return VStack(spacing: 0) {
            Capsule().fill(Theme.sunken)
                .overlay(alignment: .leading) {
                    Capsule().fill(Theme.green).frame(width: total == 0 ? 0 : 420 * CGFloat(done) / CGFloat(total))
                }
                .frame(width: 420, height: 6)
                .padding(.top, 6).padding(.bottom, 4)
                .accessibilityHidden(true)
            Text(L("flux.progress", done, total)).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted)
            if let message = model.modes.queue.first {
                FluxCard(message: message).id(message.id).padding(.top, 12)
                if model.modes.fluxReply != nil { FluxReply(message: message) } else { actions }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "checkmark").font(Theme.font(28, .semibold))
                        .foregroundStyle(ColorStyle.soft.tile(Theme.green).ink)
                        .frame(width: 64, height: 64).background(Circle().fill(ColorStyle.soft.tile(Theme.green).fill))
                        .accessibilityHidden(true)
                    Text(L("flux.empty.title")).font(Theme.font(22, .bold)).foregroundStyle(Theme.textStrong).padding(.top, 6)
                    Text(L("flux.empty.text")).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted)
                }
                .frame(maxHeight: .infinity)
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            ModeButton(title: L("action.archive"), symbol: "archivebox", key: "E") { model.fluxMove(role: "archive") }
            ModeButton(title: L("flux.later"), symbol: "clock", key: "H") { model.fluxSnooze() }
            ModeButton(title: L("compose.reply"), symbol: "arrowshape.turn.up.left", key: "R", primary: true) { model.fluxStartReply() }
            ModeButton(title: L("flux.trash"), symbol: "trash", key: "⌫") { model.fluxMove(role: "trash") }
        }
        .padding(.top, 12).padding(.bottom, 4)
    }

    private var today: some View {
        VStack(alignment: .leading, spacing: 6) {
            title(L("flux.today"))
            ForEach(FluxPile.allCases, id: \.self) { pile in
                HStack {
                    Text(L("flux.pile.\(pile.rawValue)")).font(Theme.font(12.5))
                    Spacer()
                    Text(verbatim: "\(model.modes.piles[pile] ?? 0)").font(Theme.font(12.5, .bold))
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
                .rounded(Theme.card, radius: Theme.R.row)
            }
            Text(L("flux.note")).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 8).padding(.vertical, 6)
        }
        .padding(.horizontal, 8).padding(.vertical, 10)
        .frame(width: 200)
        .frame(maxHeight: .infinity, alignment: .top)
        .surface(Theme.panel, radius: Theme.R.capsule)
    }

    private func title(_ text: String) -> some View {
        Text(text).font(Theme.font(11, .semibold)).foregroundStyle(Theme.textMuted)
            .padding(.horizontal, 8).padding(.top, 2).padding(.bottom, 8)
    }
}

private struct FluxCard: View {
    @Environment(AppModel.self) private var model
    let message: ModeMessage

    private var readable: ReadableMessage? {
        if case .ready(let readable, let summary) = model.reader, summary.uid == message.uid, summary.folderID == message.folderID {
            return readable
        }
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Avatar(name: message.sender, email: message.fromEmail ?? "")
                    VStack(alignment: .leading, spacing: 1) {
                        Text(message.sender).font(Theme.font(13, .bold))
                        Text(L("flux.toYou", modeDate(message.sentAt))).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted)
                    }
                    Spacer()
                    if let tag { ModeTag(text: tag) }
                }
                Text(model.subjectText(message.subject)).font(Theme.font(23, .bold)).foregroundStyle(Theme.textStrong)
                    .textSelection(.enabled)
                    .padding(.top, 14).padding(.bottom, 6)
                if let readable {
                    Text(verbatim: readable.readingText.isEmpty ? L("reader.noText") : readable.readingText)
                        .font(Theme.font(15)).lineSpacing(6).textSelection(.enabled)
                        .frame(maxWidth: 520, alignment: .leading)
                        .padding(.top, 14)
                    if !readable.attachments.isEmpty { OpenedFiles(attachments: readable.attachments).padding(.top, 20) }
                } else if case .failed(let error) = model.reader {
                    Text(L("reader.error", error)).foregroundStyle(Theme.danger).padding(.top, 14)
                } else {
                    Text(L("reader.loading")).foregroundStyle(Theme.textSubtle).padding(.top, 14)
                }
                Button(L("mode.openInList")) { model.showInList(message) }
                    .buttonStyle(.link).font(Theme.font(12))
                    .padding(.top, 20)
            }
            .padding(.horizontal, 36).padding(.vertical, 30)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: 640, maxHeight: .infinity)
        .surface(Theme.card, radius: Theme.R.sheet)
    }

    private var tag: String? {
        if ModeRules.looksLikeInvoice(message.subject) { return L("board.tag.invoice") }
        return (message.subject + (readable?.readingText.prefix(600) ?? "")).contains("?") ? L("board.tag.question") : nil
    }
}

private struct FluxReply: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool
    let message: ModeMessage

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            TextEditor(text: Binding(get: { model.modes.fluxReply ?? "" }, set: { if model.modes.fluxReply != nil { model.modes.fluxReply = $0 } }))
                .font(Theme.font(13))
                .scrollContentBackground(.hidden)
                .frame(height: 70)
                .focused($focused)
                .overlay(alignment: .topLeading) {
                    if model.modes.fluxReply?.isEmpty == true {
                        Text(L("flux.reply.placeholder", message.firstName)).font(Theme.font(13)).foregroundStyle(Theme.textSubtle)
                            .padding(.leading, 5).allowsHitTesting(false)
                    }
                }
                .accessibilityLabel(L("compose.reply"))
            HStack(spacing: 8) {
                ModeButton(title: L("remove.cancel")) { model.modes.fluxReply = nil }
                ModeButton(title: L("flux.sendNext"), symbol: "paperplane", primary: true) { model.fluxSendReply() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!model.readerIsReady || model.modes.fluxReply?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: 640)
        .rounded(Theme.sunken, radius: Theme.R.capsule)
        .padding(.top, 8)
        .task {
            // La zone de texte n'existe qu'après le premier affichage : le clavier se donne ensuite.
            try? await Task.sleep(for: .milliseconds(60))
            focused = true
        }
    }
}

extension ModeMessage {
    var sender: String { fromName.flatMap { $0.isEmpty ? nil : $0 } ?? fromEmail ?? "?" }
    var firstName: String { String(sender.split(separator: " ").first ?? "?") }
}

/// Aujourd'hui : l'heure ; hier ; sinon la date courte.
func modeDate(_ epoch: Int64) -> String {
    let date = Date(timeIntervalSince1970: TimeInterval(epoch))
    let calendar = Calendar.current
    if calendar.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
    if calendar.isDateInYesterday(date) { return L("mode.yesterday") }
    return date.formatted(.dateTime.day().month(.abbreviated))
}
