import MAiLSCore
import SwiftUI

struct BoardActions: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var modes = model.modes
        TextField(L("board.filter"), text: $modes.cardFilter)
            .textFieldStyle(.plain)
            .padding(.horizontal, 12)
            .frame(width: 260, height: 32)
            .rounded(Theme.panel, radius: Theme.R.row)
            .focused($focused)
            .onKeyPress(.escape) { modes.cardFilter = ""; focused = false; return .handled }
            .onChange(of: modes.focusFilterTick) { focused = true }
        ModeButton(title: L("compose.new"), symbol: "square.and.pencil", primary: true) { model.writeMessage() }
            .disabled(!model.canCompose)
    }
}

/// Quatre colonnes d'après ce que chaque message attend ; le rangement reste sur ce Mac.
struct BoardView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .trailing) {
            HStack(spacing: Theme.M.margin) {
                ForEach(BoardLane.allCases, id: \.self) { LaneColumn(lane: $0) }
            }
            if let card = model.openedCard {
                CardPanel(card: card).id(card.id).transition(.move(edge: .trailing))
            }
        }
        .animation(reduceMotion ? nil : .timingCurve(0.32, 0.72, 0, 1, duration: 0.28), value: model.modes.openedCard)
    }
}

private struct LaneColumn: View {
    @Environment(AppModel.self) private var model
    let lane: BoardLane
    @State private var aimed = false

    var body: some View {
        let cards = model.filtered(lane)
        VStack(spacing: 0) {
            HStack {
                Text(L("board.lane.\(lane.rawValue)")).font(Theme.font(13, .bold)).foregroundStyle(Theme.textStrong)
                Spacer()
                Text(verbatim: "\(cards.count)").font(Theme.font(11, .bold)).foregroundStyle(Theme.textMuted)
            }
            .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 8)
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(cards.prefix(60)) { CardTile(card: $0) }
                    if cards.isEmpty {
                        Text(L("board.drop")).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(8)
                    }
                }
                .padding([.horizontal, .bottom], 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .surface(Theme.panel, radius: Theme.R.capsule)
        .overlay(RoundedRectangle(cornerRadius: Theme.R.capsule, style: .continuous)
            .strokeBorder(aimed ? ColorPrefs.shared.style(.interface).primary.ink : .clear, lineWidth: 2).allowsHitTesting(false))
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first, model.modes.cards.contains(where: { $0.id == id }) else { return false }
            model.moveCard(id, to: lane)
            return true
        } isTargeted: { aimed = $0 }
    }
}

private func who(_ card: BoardCard) -> (name: String, email: String) {
    guard card.mine else { return (card.message.sender, card.message.fromEmail ?? "") }
    let first = HeaderParser.parseAddresses(card.message.toText ?? "").first
    return (first.map { $0.name ?? $0.email } ?? "?", first?.email ?? "")
}

private struct CardTile: View {
    @Environment(AppModel.self) private var model
    let card: BoardCard

    var body: some View {
        let person = who(card)
        let loaded = model.modes.texts[card.message.id]
        let preview = loaded.map { String($0.text.split(whereSeparator: \.isNewline).joined(separator: " ").prefix(140)) } ?? ""
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Avatar(name: person.name, email: person.email, size: 24)
                Text(verbatim: "\(person.name) · \(modeDate(card.message.sentAt))")
                    .font(Theme.font(11.5)).foregroundStyle(Theme.textMuted).lineLimit(1)
            }
            .padding(.bottom, 3)
            Text(model.subjectText(card.message.subject)).font(Theme.font(13, .bold)).lineLimit(2)
            if !preview.isEmpty {
                Text(preview).font(Theme.font(12)).foregroundStyle(Theme.textMuted).lineLimit(2)
            }
            if tag(preview) != nil || card.message.attachmentCount > 0 {
                HStack(spacing: 6) {
                    if let tag = tag(preview) { ModeTag(text: tag.text, color: tag.color) }
                    if card.message.attachmentCount > 0 {
                        ModeTag(text: "\(card.message.attachmentCount)", color: Theme.blue, symbol: "paperclip")
                    }
                }
                .padding(.top, 5)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 11)
        .surface(Theme.card, radius: Theme.R.capsule)
        .contentShape(.dragPreview, RoundedRectangle(cornerRadius: Theme.R.capsule))
        .contentShape(Rectangle())
        .onTapGesture { model.openCard(card.id) }
        .draggable(card.id)
        .contextMenu {
            ForEach(BoardLane.allCases, id: \.self) { lane in
                Button(L("board.moveTo.lane", L("board.lane.\(lane.rawValue)"))) { model.moveCard(card.id, to: lane) }.disabled(lane == card.lane)
            }
            Divider()
            Button(L("mode.openInList")) { model.showInList(card.message) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.openCard(card.id) }
        .task(id: card.message.id) { await model.loadModeText(card.message) }
    }

    private func tag(_ preview: String) -> (text: String, color: Color)? {
        switch card.lane {
        case .done: (L("board.tag.done"), Theme.green)
        case .waiting: (L("board.tag.waiting"), Theme.blue)
        case .read:
            if ModeRules.looksLikeInvoice(card.message.subject) { (L("board.tag.invoice"), Theme.orange) }
            else { (L(card.message.bulk ? "board.tag.newsletter" : "board.tag.info"), Theme.orange) }
        case .answer: (card.message.subject + preview).contains("?") ? (L("board.tag.question"), Theme.orange) : nil
        }
    }
}

/// Le message d'une carte, dans un volet à droite.
private struct CardPanel: View {
    @Environment(AppModel.self) private var model
    let card: BoardCard

    var body: some View {
        let person = who(card)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Avatar(name: person.name, email: person.email)
                VStack(alignment: .leading, spacing: 1) {
                    Text(person.name).font(Theme.font(13, .bold)).lineLimit(1)
                    Text(modeDate(card.message.sentAt)).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted)
                }
                Spacer()
                ModeButton(title: "", symbol: "xmark") { model.closeCard() }.accessibilityLabel(L("board.close"))
            }
            Text(model.subjectText(card.message.subject)).font(Theme.font(18, .bold)).foregroundStyle(Theme.textStrong)
                .textSelection(.enabled).padding(.vertical, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch model.reader {
                    case .ready(let readable, _):
                        Text(verbatim: readable.readingText.isEmpty ? L("reader.noText") : readable.readingText)
                            .font(Theme.font(14)).lineSpacing(5).textSelection(.enabled)
                        if !readable.attachments.isEmpty { OpenedFiles(attachments: readable.attachments) }
                    case .failed(let error): Text(L("reader.error", error)).foregroundStyle(Theme.danger)
                    default: Text(L("reader.loading")).foregroundStyle(Theme.textSubtle)
                    }
                    Button(L("mode.openInList")) { model.showInList(card.message) }.buttonStyle(.link).font(Theme.font(12))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(L("board.moveTo")).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted).padding(.top, 10).padding(.bottom, 6)
            WrapLayout(spacing: 6) {
                ForEach(BoardLane.allCases, id: \.self) { lane in
                    ModeButton(title: L("board.lane.\(lane.rawValue)"), primary: lane == card.lane) {
                        model.moveCard(card.id, to: lane)
                        model.closeCard()
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 460)
        .frame(maxHeight: .infinity)
        .floatingSurface()
    }
}
