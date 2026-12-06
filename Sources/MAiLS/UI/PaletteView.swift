import MAiLSCore
import SwiftUI

/// Une ligne de la palette ⌘K.
private struct Command: Identifiable {
    let id: String
    let title: String
    var hint = ""
    let run: () -> Void
}

/// Palette ⌘K (maquette `maquettes/idees.html`, écran B) : actions, dossiers, correspondants.
struct PaletteView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @FocusState private var focused: Bool
    @State private var query = ""
    @State private var index = 0
    @State private var contacts: [MailAddress] = []

    var body: some View {
        let list = commands
        ZStack(alignment: .top) {
            Theme.scrim.contentShape(Rectangle()).onTapGesture(perform: close)
            VStack(spacing: 6) {
                TextField("", text: $query, prompt: Text(L("palette.prompt")))
                    .textFieldStyle(.plain).font(Theme.font(15)).foregroundStyle(Theme.textStrong)
                    .focused($focused)
                    .padding(.horizontal, 12).frame(height: 40)
                    .rounded(Theme.field, radius: Theme.R.row)
                    .accessibilityLabel(L("palette.prompt"))
                    .onSubmit { run(list) }
                    .onKeyPress(.downArrow) { index = min(index + 1, max(0, list.count - 1)); return .handled }
                    .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
                    .onKeyPress(.escape) { close(); return .handled }
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(list.enumerated()), id: \.element.id) { position, command in
                                row(command, selected: position == index).id(position)
                            }
                            if list.isEmpty {
                                Text(L("palette.empty")).font(Theme.font(12.5)).foregroundStyle(Theme.textMuted).padding(14)
                            }
                        }
                    }
                    .frame(maxHeight: 360)
                    .fixedSize(horizontal: false, vertical: list.count < 9)
                    .onChange(of: index) { proxy.scrollTo(index) }
                }
            }
            .padding(10)
            .frame(width: 560)
            .floatingSurface()
            .padding(.top, 100)
        }
        .onAppear {
            query = model.paletteQuery
            focused = true
        }
        .onChange(of: query) { index = 0 }
        .task(id: query) { contacts = (try? await model.store.contacts(matching: query)) ?? [] }
        .accessibilityAddTraits(.isModal)
    }

    private func close() { model.showPalette = false }

    private func run(_ list: [Command]) {
        guard list.indices.contains(index) else { return }
        let command = list[index]
        close()
        command.run()
    }

    private func row(_ command: Command, selected: Bool) -> some View {
        let look = ColorPrefs.shared.style(.interface).primary
        return Button { close(); command.run() } label: {
            HStack {
                Text(command.title).lineLimit(1)
                Spacer()
                Text(command.hint).font(Theme.font(11)).opacity(0.7)
            }
            .font(Theme.font(13))
            .foregroundStyle(selected ? look.ink : Theme.text)
            .padding(.horizontal, 12).frame(height: 36)
            .rounded(selected ? look.fill : .clear, radius: Theme.R.row)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var commands: [Command] {
        var all: [Command] = []
        func add(_ id: String, _ title: String, _ hint: String = "", when condition: Bool = true, run: @escaping () -> Void) {
            if condition { all.append(Command(id: id, title: title, hint: hint, run: run)) }
        }
        let message = model.selectedMessage != nil
        add("archive", L("action.archive"), "E", when: model.canMove(toRole: "archive")) { model.move(toRole: "archive") }
        add("trash", L("action.trash"), "#", when: model.canMove(toRole: "trash")) { model.move(toRole: "trash") }
        add("reply", L("compose.reply"), "R", when: model.canAnswer) { model.answer(.reply) }
        add("replyAll", L("compose.replyAll"), "A", when: model.canAnswer) { model.answer(.replyAll) }
        add("forward", L("compose.forward"), "F", when: model.canAnswer) { model.answer(.forward) }
        add("read", model.selectedIsRead ? L("action.markUnread") : L("action.markRead"), "M", when: message) { model.toggleRead() }
        for choice in model.snoozeChoices {
            add("snooze\(choice.preset)", L("palette.snooze", L("outbox.preset.\(choice.preset)")), "H", when: message) {
                model.snoozeSelected(until: choice.date)
            }
        }
        add("snoozeCustom", L("palette.snooze", L("outbox.preset.custom")), "H", when: message) { model.pickingSnooze = true }
        add("unsnooze", L("later.unsnooze"), when: message && model.selectedIsSnoozed) { model.unsnoozeSelected() }
        for days in [2, 7] {
            add("follow\(days)", L("later.followUp.in", days), when: message) { model.followUpSelected(days: days) }
        }
        add("unfollow", L("later.followUp.done"), when: message && model.selectedNeedsFollowUp) { model.cancelFollowUpSelected() }
        for label in FlagLabel.allCases {
            add("label\(label.rawValue)", L("palette.label", LabelNames.name(label)), "F \(label.rawValue)", when: model.canLabel) { model.labelSelected(label) }
        }
        add("labelDone", L("label.done"), "⌥F", when: model.canLabel && model.selectedLabel != nil) { model.doneSelected() }
        add("labelRemove", L("label.remove"), "F 0", when: model.canLabel && model.selectedLabel != nil) { model.labelSelected(nil) }
        add("todo", L("label.section"), when: true) { model.selectBox(.labeled(nil)) }
        add("unsubscribe", L("filter.unsubscribe"), "U", when: model.canUnsubscribe) { model.unsubscribe() }
        add("move", L("sort.menu.move"), "⇧⌘M", when: message) { model.sorting.picking = true }
        add("pdf", L("pdf.menu"), "⇧⌘E", when: message) { model.exporting = true }
        add("new", L("compose.new"), "C", when: model.canCompose) { model.writeMessage() }
        add("attachments", L("att.box")) { model.openAttachments() }
        add("summary", L("ai.summarize"), when: message && AppModel.canSummarize) { model.summarize() }
        add("translate", L("ai.translate"), when: model.foreignLanguage != nil) { model.translate() }
        add("outbox", L("outbox.title")) { model.compose.outboxShown = true }
        add("signatures", L("sig.menu"), "⇧⌘G") { model.openSignatures() }
        add("refresh", L("menu.refresh"), "⇧⌘N") { model.refresh() }
        add("settings", L("sidebar.settings"), "⌘,") { openSettings() }

        var found = all.filter { CommandSearch.matches($0.title, query: query) }
            .enumerated()
            .sorted { (CommandSearch.rank($0.element.title, query: query), $0.offset) < (CommandSearch.rank($1.element.title, query: query), $1.offset) }
            .map(\.element)
        // Les dossiers et les correspondants n'apparaissent qu'à la saisie : la liste de départ reste courte.
        if query.trimmingCharacters(in: .whitespaces).count >= 2 {
            let folders = model.folders.filter { CommandSearch.matches(model.shortName($0), query: query) }.prefix(6)
            found += folders.map { folder in
                Command(id: "folder\(folder.id)", title: L("palette.goTo", model.shortName(folder))) { model.selectFolder(folder.id) }
            }
            found += contacts.map { contact in
                Command(id: "contact\(contact.email)", title: L("palette.writeTo", contact.name ?? contact.email), hint: contact.email) {
                    model.writeMessage(to: contact.email)
                }
            }
        }
        return found
    }
}

/// « Reporter jusqu'au… » : la date et l'heure au choix.
struct SnoozeSheet: View {
    @Environment(AppModel.self) private var model
    @State private var date = Date().addingTimeInterval(24 * 3600)

    var body: some View {
        ZStack {
            Theme.scrim.contentShape(Rectangle()).onTapGesture { model.pickingSnooze = false }
            VStack(spacing: 14) {
                Text(L("later.snooze")).font(Theme.font(15, .bold)).foregroundStyle(Theme.textStrong)
                DatePicker("", selection: $date, in: Date()..., displayedComponents: [.date, .hourAndMinute]).labelsHidden()
                HStack(spacing: 8) {
                    Button(L("remove.cancel")) { model.pickingSnooze = false }
                        .buttonStyle(FlatButtonStyle()).keyboardShortcut(.cancelAction)
                    Button(L("later.snooze")) {
                        model.pickingSnooze = false
                        model.snoozeSelected(until: date)
                    }
                    .buttonStyle(FlatButtonStyle(kind: .primary)).keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .frame(width: 320)
            .floatingSurface()
        }
        // Départ : demain matin, pas « maintenant plus un jour » (souvent en pleine nuit).
        .onAppear { date = model.snoozeChoices.first { $0.preset == .tomorrow }?.date ?? date }
        .accessibilityAddTraits(.isModal)
    }
}
