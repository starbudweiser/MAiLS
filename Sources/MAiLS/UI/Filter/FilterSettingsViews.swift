import AppKit
import MAiLSCore
import SwiftUI

/// Groupe de réglages : un titre et une carte.
struct SettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(Theme.font(12, .semibold)).foregroundStyle(Theme.textMuted).padding(.horizontal, 8)
            VStack(spacing: 0) { content }.surface(Theme.card, radius: Theme.R.panel)
        }
        .padding(.top, 8)
    }
}

/// Rangée : titre, explication éventuelle, contrôle à droite.
struct SettingsRow<Control: View>: View {
    let title: String
    var detail: String?
    var divided = true
    @ViewBuilder let control: Control

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    if let detail { Text(detail).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 12)
                control
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minHeight: 46)
            if divided { Rectangle().fill(Theme.separator).frame(height: 0.5) }
        }
    }
}

struct FilterSettingsTab: View {
    @Environment(AppModel.self) private var model
    @State private var showTrusted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingsGroup(title: L("filter.settings.phishing")) {
                SettingsRow(title: L("filter.settings.detect"), detail: L("filter.settings.detectHelp")) { toggle(\.detectPhishing, "filter.settings.detect") }
                SettingsRow(title: L("filter.settings.links"), detail: L("filter.settings.linksHelp")) { toggle(\.disableLinks, "filter.settings.links") }
                SettingsRow(title: L("filter.settings.certain"), divided: false) {
                    Segmented(options: [false, true], selection: model.filterSettings.phishingToJunk,
                              label: { $0 ? L("folder.junk") : L("filter.settings.flagOnly") },
                              onSelect: { value in change { $0.phishingToJunk = value } })
                }
            }
            SettingsGroup(title: L("filter.view.ads")) {
                SettingsRow(title: L("filter.settings.ads"), detail: L("filter.settings.adsHelp")) { toggle(\.detectAds, "filter.settings.ads") }
                SettingsRow(title: L("filter.settings.adsOut"), detail: L("filter.settings.adsOutHelp"), divided: model.filterSettings.adsOut) {
                    toggle(\.adsOut, "filter.settings.adsOut")
                }
                if model.filterSettings.adsOut {
                    SettingsRow(title: L("filter.settings.adsFolder"), divided: false) { folderMenu }
                }
            }
            SettingsGroup(title: L("filter.settings.trust")) {
                SettingsRow(title: L("filter.settings.correspondents"), detail: L("filter.settings.correspondentsHelp")) {
                    toggle(\.trustCorrespondents, "filter.settings.correspondents")
                }
                SettingsRow(title: L("filter.settings.learn"), detail: L("filter.settings.learnHelp", model.filterStats.corrections)) {
                    Button(L("filter.settings.forget")) { model.forgetLearning() }
                        .buttonStyle(FlatButtonStyle()).disabled(model.filterStats.corrections == 0)
                }
                SettingsRow(title: L("filter.settings.accepted"), detail: L("filter.settings.acceptedCount", model.trustedSenders.count), divided: false) {
                    Button(L("filter.settings.manage")) { showTrusted = true }.buttonStyle(FlatButtonStyle())
                }
            }
            Text(L("filter.settings.note")).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted)
                .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 8).padding(.top, 4)
        }
        .sheet(isPresented: $showTrusted) {
            TrustedSheet().environment(model).presentationBackground(Theme.floating)
        }
    }

    private func change(_ edit: (inout FilterSettings) -> Void) {
        var settings = model.filterSettings
        edit(&settings)
        model.saveFilterSettings(settings)
    }

    private func toggle(_ key: WritableKeyPath<FilterSettings, Bool>, _ label: String) -> some View {
        Toggle(L(label), isOn: Binding(get: { model.filterSettings[keyPath: key] }, set: { value in change { $0[keyPath: key] = value } }))
            .labelsHidden().toggleStyle(.switch).tint(ColorStyle.switchTint)
    }

    private var folderMenu: some View {
        let junk = model.folders.first { $0.role == "junk" }?.path
        let current = model.filterSettings.adsFolder ?? junk ?? ""
        return Picker(L("filter.settings.adsFolder"), selection: Binding(
            get: { current }, set: { value in change { $0.adsFolder = value == junk ? nil : value } })) {
            ForEach(model.folders.filter { !["inbox", "sent", "drafts", "trash"].contains($0.role ?? "") }) { folder in
                Text(folder.role == nil ? folder.displayPath : model.displayName(for: folder)).tag(folder.path)
            }
        }
        .labelsHidden()
        .frame(maxWidth: 260)
    }
}

/// Champ « adresse ou domaine » avec son bouton.
private struct AddressEntry: View {
    let onAdd: (String) -> Bool
    @State private var text = ""
    @State private var invalid = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                TextField(L("filter.entry.placeholder"), text: $text)
                    .modifier(CapsuleField(height: 34, fill: Theme.floatingControl, focused: focused))
                    .focused($focused)
                    .onSubmit(add)
                    .onChange(of: text) { invalid = false }
                Button(L("filter.entry.add"), action: add).buttonStyle(FlatButtonStyle()).disabled(text.isEmpty)
            }
            if invalid { Text(L("filter.entry.invalid")).font(Theme.font(11.5)).foregroundStyle(Theme.danger) }
        }
    }

    private func add() {
        if onAdd(text) { text = "" } else { invalid = true }
    }
}

private struct TrustedSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("filter.settings.accepted")).font(Theme.font(16, .bold)).foregroundStyle(Theme.textStrong)
            AddressEntry { model.addTrusted($0) }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.trustedSenders, id: \.self) { pattern in
                        SettingsRow(title: pattern) {
                            Button(L("filter.trusted.remove")) { model.removeTrusted(pattern) }.buttonStyle(FlatButtonStyle())
                        }
                    }
                }
            }
            .frame(height: 240)
            HStack { Spacer(); Button(L("action.failed.ok")) { dismiss() }.buttonStyle(FlatButtonStyle(kind: .primary)).keyboardShortcut(.defaultAction) }
        }
        .padding(24)
        .frame(width: 480)
        .font(Theme.font(13))
        .foregroundStyle(Theme.text)
    }
}

/// Fichiers d'Apple lus, en attente de la confirmation.
private struct ImportDraft {
    var list: AppleBlockImport.Result?
    var rules: AppleBlockImport.Result?
    var correspondents: Set<String> = []
}

struct BlockedSendersTab: View {
    @Environment(AppModel.self) private var model
    @State private var search = ""
    @State private var adding = false
    @State private var draft: ImportDraft?
    @State private var message: String?
    @FocusState private var searchFocused: Bool

    private var shown: [BlockedSender] {
        let needle = search.lowercased()
        return needle.isEmpty ? model.blockedSenders
            : model.blockedSenders.filter { $0.pattern.contains(needle) || ($0.name?.lowercased().contains(needle) ?? false) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField(model.blockedSenders.count > 1 ? L("filter.blocked.search", model.blockedSenders.count) : L("toolbar.search"), text: $search)
                    .modifier(CapsuleField(height: 34, focused: searchFocused))
                    .focused($searchFocused)
                Button { adding.toggle() } label: { Label(L("filter.entry.add"), systemImage: "plus") }.buttonStyle(FlatButtonStyle()).fixedSize()
                Button { chooseBlockList() } label: { Label(L("filter.blocked.import"), systemImage: "square.and.arrow.down") }
                    .buttonStyle(FlatButtonStyle()).fixedSize()
            }
            if adding { AddressEntry { model.addBlocked($0) } }
            if let message { Text(message).font(Theme.font(12)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true) }
            list
            HStack {
                Text(L("filter.blocked.defaultAction")).font(Theme.font(12)).foregroundStyle(Theme.textMuted)
                Spacer()
                Segmented(options: BlockAction.allCases, selection: model.filterSettings.blockedAction, label: { $0.label }) { action in
                    var settings = model.filterSettings
                    settings.blockedAction = action
                    model.saveFilterSettings(settings)
                }
            }
            .padding(.horizontal, 8)
        }
        .sheet(isPresented: Binding(get: { draft != nil }, set: { if !$0 { draft = nil } })) {
            if let current = draft {
                ImportSheet(draft: current, chooseRules: chooseRules, onCancel: { draft = nil }) { addresses, names in
                    draft = nil
                    Task { message = L("filter.import.done", await model.importBlocked(addresses, withNames: names)) }
                }
                .environment(model)
                .presentationBackground(Theme.floating)
            }
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if shown.isEmpty {
                    Text(L("filter.blocked.empty")).foregroundStyle(Theme.textMuted).frame(maxWidth: .infinity).padding(28)
                }
                ForEach(shown) { sender in
                    SettingsRow(title: sender.name ?? sender.pattern,
                                detail: sender.name != nil ? sender.pattern : (sender.pattern.hasPrefix("@") ? L("filter.blocked.wholeDomain") : nil)) {
                        HStack(spacing: 12) {
                            Text(sender.source == .apple ? "Apple Mail" : Brand.name)
                                .font(Theme.font(10.5, .bold)).foregroundStyle(Theme.textMuted)
                                .padding(.horizontal, 7).frame(height: 18).rounded(Theme.control, radius: 4)
                            Text(sender.action.label).font(Theme.font(11)).foregroundStyle(Theme.textMuted)
                            Button(L("filter.blocked.unblock")) { model.unblock(sender.pattern) }.buttonStyle(FlatButtonStyle())
                        }
                    }
                }
            }
        }
        .frame(height: 320)
        .surface(Theme.card, radius: Theme.R.panel)
    }

    // MARK: Import (bac à sable : seule la liste de blocage d'Apple est lisible d'office, en lecture seule ;
    // tout autre fichier est désigné par l'utilisateur)

    /// Le vrai dossier personnel (dans le bac à sable, `NSHomeDirectory` désigne le conteneur de l'appli).
    private var realHome: URL? {
        getpwuid(getuid())?.pointee.pw_dir.map { URL(fileURLWithPath: String(cString: $0)) }
    }

    private func chooseFile(folder: String, name: String) -> AppleBlockImport.Result? {
        let panel = NSOpenPanel()
        panel.message = L("filter.import.panel", name)
        panel.prompt = L("filter.import.choose")
        panel.showsHiddenFiles = true
        panel.allowedContentTypes = [.propertyList]
        panel.directoryURL = realHome?.appendingPathComponent(folder)
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do {
            return try AppleBlockImport.read(try Data(contentsOf: url))
        } catch AppleBlockImport.Failure.unknownFormat {
            message = L("filter.import.unknown")
        } catch {
            message = L("filter.import.unreadable")
        }
        return nil
    }

    /// La liste de blocage à son emplacement habituel ; `nil` si elle est absente ou illisible.
    private func appleBlockList() -> AppleBlockImport.Result? {
        guard let url = realHome?.appendingPathComponent("Library/Preferences/com.apple.cmfsyncagent.plist"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? AppleBlockImport.read(data)
    }

    private func chooseBlockList() {
        message = nil
        guard let result = appleBlockList() ?? chooseFile(folder: "Library/Preferences", name: "com.apple.cmfsyncagent.plist")
        else { return }
        var new = ImportDraft()
        if result.fromRules { new.rules = result } else { new.list = result }
        Task { await present(new) }
    }

    private func chooseRules() {
        guard var current = draft, let result = chooseFile(folder: "Library/Mail/V10/MailData", name: "SyncedRules.plist"),
              result.fromRules else { return }
        current.rules = result
        Task { await present(current) }
    }

    private func present(_ new: ImportDraft) async {
        var new = new
        let all = (new.list?.addresses ?? []) + (new.rules?.addresses ?? [])
        let yearAgo = Int64(Date().timeIntervalSince1970) - 365 * 24 * 3600
        new.correspondents = (try? await model.store.correspondents(among: all, since: yearAgo)) ?? []
        draft = new
    }
}

private struct ImportSheet: View {
    @Environment(AppModel.self) private var model
    let draft: ImportDraft
    let chooseRules: () -> Void
    let onCancel: () -> Void
    let onImport: ([String], Bool) -> Void
    @State private var useList = true
    @State private var useRules = true
    @State private var useNames = false
    @State private var useCorrespondents = false

    /// Adresses pas encore bloquées, sans doublon, séparées de celles à qui l'on a écrit.
    private var fresh: (list: [String], rules: [String], known: [String]) {
        var seen = Set(model.blockedSenders.map(\.pattern))
        func new(_ addresses: [String]) -> [String] { addresses.filter { seen.insert($0).inserted } }
        let list = new(draft.list?.addresses ?? [])
        let rules = new(draft.rules?.addresses ?? [])
        let known = (list + rules).filter(draft.correspondents.contains)
        return (list.filter { !draft.correspondents.contains($0) }, rules.filter { !draft.correspondents.contains($0) }, known)
    }

    var body: some View {
        let found = fresh
        let chosen = (useList ? found.list : []) + (useRules ? found.rules : []) + (useCorrespondents ? found.known : [])
        VStack(alignment: .leading, spacing: 0) {
            Text(L("filter.import.title")).font(Theme.font(19, .bold)).foregroundStyle(Theme.textStrong)
                .fixedSize(horizontal: false, vertical: true)
            Text(L("filter.import.explain")).font(Theme.font(12.5)).foregroundStyle(Theme.textMuted)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 6).padding(.bottom, 14)
            VStack(spacing: 0) {
                if draft.list != nil {
                    check($useList, L("filter.import.addresses", found.list.count), L("filter.import.addressesHelp"))
                }
                if draft.rules != nil {
                    check($useRules, L("filter.import.rules", found.rules.count), L("filter.import.rulesHelp"))
                } else {
                    SettingsRow(title: L("filter.import.addRules"), detail: L("filter.import.rulesHelp")) {
                        Button(L("filter.import.choose"), action: chooseRules).buttonStyle(FlatButtonStyle())
                    }
                }
                check($useNames, L("filter.import.names"), L("filter.import.namesHelp"))
                if let phones = draft.list?.phoneNumbers, phones > 0 {
                    SettingsRow(title: L("filter.import.phones", phones), detail: L("filter.import.phonesHelp")) {
                        Text(L("filter.import.ignored")).font(Theme.font(10.5, .bold)).foregroundStyle(Theme.textMuted)
                    }
                }
                if !found.known.isEmpty {
                    check($useCorrespondents, L("filter.import.known", found.known.count),
                          found.known.prefix(3).joined(separator: ", "), warning: true)
                }
            }
            .surface(Theme.card, radius: Theme.R.panel)
            HStack(spacing: 8) {
                Spacer()
                Button(L("remove.cancel"), action: onCancel).buttonStyle(FlatButtonStyle()).keyboardShortcut(.cancelAction)
                Button(L("filter.import.confirm", chosen.count)) { onImport(chosen, useNames) }
                    .buttonStyle(FlatButtonStyle(kind: .primary)).disabled(chosen.isEmpty)
            }
            .padding(.top, 20)
        }
        .padding(24)
        .frame(width: 640)
        .font(Theme.font(13))
        .foregroundStyle(Theme.text)
    }

    private func check(_ value: Binding<Bool>, _ title: String, _ detail: String, warning: Bool = false) -> some View {
        Button { value.wrappedValue.toggle() } label: {
            SettingsRow(title: title, detail: detail) {
                HStack(spacing: 8) {
                    if warning { Pill(text: L("filter.import.verify"), color: Theme.warning) }
                    CheckMark(on: value.wrappedValue)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(value.wrappedValue ? .isSelected : [])
    }
}
