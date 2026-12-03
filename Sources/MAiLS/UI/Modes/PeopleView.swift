import MAiLSCore
import SwiftUI

/// « 1 message », « 3 messages ».
func counted(_ key: String, _ count: Int) -> String { count == 1 ? L(key + ".one") : L(key, count) }

struct PeopleActions: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ModeButton(title: L("compose.new"), symbol: "square.and.pencil", key: "C") { model.writeMessage() }
            .disabled(!model.canCompose)
        ModeButton(title: L("people.files"), symbol: "sidebar.right") { model.modes.filesShown.toggle() }
            .accessibilityAddTraits(model.modes.filesShown ? .isSelected : [])
    }
}

/// Un fil par correspondant : la liste des personnes, l'échange, les fichiers échangés.
struct PeopleView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: Theme.M.margin) {
            list.frame(width: 270)
            Group {
                if model.modes.person == ModesState.others {
                    others
                } else if let person = model.modes.people.persons.first(where: { $0.email == model.modes.person }) {
                    Conversation(person: person)
                } else {
                    Text(L("people.empty")).foregroundStyle(Theme.textSubtle).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .surface(Theme.card, radius: Theme.R.capsule)
            .clipShape(RoundedRectangle(cornerRadius: Theme.R.capsule, style: .continuous))
            if model.modes.filesShown, let person = model.modes.people.persons.first(where: { $0.email == model.modes.person }) {
                files(person).frame(width: 250)
            }
        }
    }

    private var list: some View {
        @Bindable var modes = model.modes
        return VStack(spacing: 0) {
            TextField(L("people.search"), text: $modes.personSearch)
                .textFieldStyle(.plain)
                .padding(.horizontal, 12).frame(height: 34)
                .rounded(Theme.sunken, radius: Theme.R.row)
                .padding(10)
                .onKeyPress(.escape) { modes.personSearch = ""; model.releaseKeyboard(); return .handled }
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(model.shownPeople) { person in
                            PersonRow(person: person).id(person.email)
                        }
                        if !model.modes.people.others.isEmpty { othersRow }
                    }
                }
                .onChange(of: model.modes.person) { _, person in if let person { scroll.scrollTo(person) } }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .surface(Theme.panel, radius: Theme.R.capsule)
        .clipShape(RoundedRectangle(cornerRadius: Theme.R.capsule, style: .continuous))
    }

    @ViewBuilder private var othersRow: some View {
        Text(L("people.notPeople")).font(Theme.font(11, .semibold)).foregroundStyle(Theme.textMuted)
            .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 4)
        Button { model.selectPerson(ModesState.others) } label: {
            HStack(spacing: 10) {
                Avatar(name: L("people.others"), email: ModesState.others)
                VStack(alignment: .leading, spacing: 1) {
                    Text(L("people.others")).font(Theme.font(13, .bold)).lineLimit(1)
                    Text(counted("people.others.count", model.modes.people.othersUnread)).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(model.modes.person == ModesState.others ? Theme.selected : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var others: some View {
        VStack(spacing: 0) {
            Text(L("people.others")).font(Theme.font(13, .bold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).frame(height: 58)
            Rectangle().fill(Theme.separator).frame(height: 0.5)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.modes.people.others.prefix(200)) { message in
                        Button { model.showInList(message) } label: {
                            HStack(spacing: 10) {
                                Avatar(name: message.sender, email: message.fromEmail ?? "", size: 26)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(message.sender).font(Theme.font(12.5, message.flags.contains(.seen) ? .regular : .bold)).lineLimit(1)
                                    Text(model.subjectText(message.subject)).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted).lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                Text(modeDate(message.sentAt)).font(Theme.font(11)).foregroundStyle(Theme.textMuted)
                            }
                            .padding(.horizontal, 16).padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(L("mode.openInList"))
                    }
                }
            }
        }
    }

    private func files(_ person: Correspondent) -> some View {
        let entries: [(message: ModeMessage, name: String)] = model.modes.exchange.reversed().flatMap { message in
            (model.modes.texts[message.id]?.files ?? []).map { (message, $0) }
        }
        return ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(L("people.exchangedWith", person.displayName).uppercased())
                    .font(Theme.font(11, .semibold)).foregroundStyle(Theme.textMuted).padding(.horizontal, 2)
                if entries.isEmpty {
                    Text(L("people.noFiles")).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted)
                }
                ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                    ModeFileChip(name: entry.name,
                                 detail: "\(L(entry.message.role == "sent" ? "people.sent" : "people.received")) · \(modeDate(entry.message.sentAt))") {
                        model.showInList(entry.message)
                    }
                    .help(L("mode.openInList"))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .surface(Theme.panel, radius: Theme.R.capsule)
    }
}

private struct PersonRow: View {
    @Environment(AppModel.self) private var model
    let person: Correspondent

    var body: some View {
        let on = model.modes.person == person.email
        let preview = model.modes.texts[person.latest.id].map { $0.text.split(whereSeparator: \.isNewline).joined(separator: " ") }
        let line = preview.flatMap { $0.isEmpty ? nil : String($0.prefix(120)) } ?? model.subjectText(person.latest.subject)
        return Button { model.selectPerson(person.email) } label: {
            HStack(spacing: 10) {
                Avatar(name: person.displayName, email: person.email)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(person.displayName).font(Theme.font(13, .bold)).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(modeDate(person.latest.sentAt)).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted).fixedSize()
                    }
                    Text(person.latestIsMine ? L("people.you", line) : line)
                        .font(Theme.font(11.5)).foregroundStyle(Theme.textMuted).lineLimit(1)
                }
                if person.unread > 0, !on, !model.modes.viewed.contains(person.email) {
                    Circle().fill(ColorPrefs.shared.style(.interface).primary.ink).frame(width: 8, height: 8)
                        .accessibilityLabel(L("people.unread"))
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(on ? Theme.selected : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .task(id: person.latest.id) { await model.loadModeText(person.latest) }
    }
}

private struct Conversation: View {
    @Environment(AppModel.self) private var model
    let person: Correspondent

    var body: some View {
        @Bindable var modes = model.modes
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Avatar(name: person.displayName, email: person.email)
                VStack(alignment: .leading, spacing: 1) {
                    Text(person.displayName).font(Theme.font(13, .bold)).lineLimit(1).help(person.email)
                    Text(counted("people.count", modes.exchange.count)).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted)
                }
                Spacer(minLength: 8)
                ModeButton(title: L("flux.later"), symbol: "clock") { model.snoozePerson() }
                ModeButton(title: L("action.archive"), symbol: "archivebox") { model.archivePerson() }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Rectangle().fill(Theme.separator).frame(height: 0.5)
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(Array(modes.exchange.enumerated()), id: \.element.id) { index, message in
                        if index == 0 || topic(modes.exchange[index - 1].subject) != topic(message.subject) {
                            Text(topic(message.subject)).font(Theme.font(11, .semibold)).foregroundStyle(Theme.textMuted)
                                .lineLimit(1)
                                .padding(.horizontal, 10).padding(.vertical, 3)
                                .rounded(Theme.sunken, radius: Theme.R.button)
                                .padding(.vertical, 6)
                        }
                        Bubble(message: message)
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 16)
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.bottom)
            .id(person.email)
            Rectangle().fill(Theme.separator).frame(height: 0.5)
            HStack(spacing: 8) {
                ModeButton(title: "", symbol: "paperclip") { model.writeMessage(to: person.email) }
                    .help(L("people.attach"))
                    .accessibilityLabel(L("people.attach"))
                    .disabled(!model.canCompose)
                TextField(L("people.reply", String(person.displayName.split(separator: " ").first ?? "")), text: $modes.personReply)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 14).frame(height: 38)
                    .rounded(Theme.sunken, radius: 10)
                    .onSubmit { model.sendPersonReply() }
                    .onKeyPress(.escape) { model.releaseKeyboard(); return .handled }
                ModeButton(title: L("compose.send"), symbol: "paperplane", primary: true) { model.sendPersonReply() }
                    .disabled(modes.personReply.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
        }
    }

    /// L'objet sans ses « Re: » et « Fwd: ».
    private func topic(_ subject: String) -> String {
        var rest = Substring(subject)
        while let prefix = ["re:", "re :", "fwd:", "fw:", "tr:", "tr :", "rv:", "r:"].first(where: { rest.lowercased().hasPrefix($0) }) {
            rest = rest.dropFirst(prefix.count).drop(while: \.isWhitespace)
        }
        return model.subjectText(String(rest))
    }
}

private struct Bubble: View {
    @Environment(AppModel.self) private var model
    let message: ModeMessage

    var body: some View {
        let mine = message.role == "sent"
        let loaded = model.modes.texts[message.id]
        HStack {
            if mine { Spacer(minLength: 100) }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: loaded.map { $0.text.isEmpty ? L("reader.noText") : String($0.text.prefix(1500)) } ?? L("reader.loading"))
                    .font(Theme.font(13.5)).lineSpacing(3).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if let loaded, loaded.text.count > 1500 {
                    Button(L("mode.openInList")) { model.showInList(message) }.buttonStyle(.link).font(Theme.font(12))
                }
                ForEach(Array((loaded?.files ?? []).enumerated()), id: \.offset) { _, name in
                    ModeFileChip(name: name) { model.showInList(message) }
                }
                Text(modeDate(message.sentAt)).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .rounded(mine ? ColorPrefs.shared.style(.interface).primary.fill : Theme.control, radius: 14)
            .contextMenu { Button(L("mode.openInList")) { model.showInList(message) } }
            if !mine { Spacer(minLength: 100) }
        }
        .task(id: message.id) { await model.loadModeText(message) }
    }
}
