import MAiLSCore
import SwiftUI

/// Réglages (⌘,), maquette `maquettes/reglages.html`, A : une colonne de douze pages courtes en quatre familles,
/// dans une fenêtre de 760 × 540.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    enum Page: String, CaseIterable {
        case appearance, colors, modes, sending, labels, filtering, blocked, sorting, accounts, notifications, agent, app

        var title: String {
            switch self {
            case .appearance: L("appearance.title")
            case .colors: L("colors.title")
            case .app: Brand.name
            default: L("settings.tab.\(rawValue)")
            }
        }

        var symbol: String {
            switch self {
            case .appearance: "eye"
            case .colors: "paintpalette"
            case .modes: "square.grid.2x2"
            case .sending: "paperplane"
            case .labels: "flag"
            case .filtering: "shield"
            case .blocked: "nosign"
            case .sorting: "line.3.horizontal.decrease"
            case .accounts: "person"
            case .notifications: "bell"
            case .agent: "powerplug"
            case .app: "macwindow"
            }
        }

        var color: Color {
            switch self {
            case .appearance, .sending: Theme.blue
            case .colors, .app: Theme.orange
            case .modes, .agent: Theme.indigo
            case .labels, .notifications: Theme.palette[4]
            case .filtering, .blocked: Theme.red
            case .sorting, .accounts: Theme.green
            }
        }
    }

    /// Les quatre familles de la colonne.
    private static let families: [(title: String, pages: [Page])] = [
        ("settings.side.reading", [.appearance, .colors, .modes]),
        ("settings.side.writing", [.sending, .labels]),
        ("settings.side.sorting", [.filtering, .blocked, .sorting]),
        ("settings.side.system", [.accounts, .notifications, .agent, .app]),
    ]

    @State private var page = Page.appearance
    @State private var appearance = Appearance.saved
    @State private var updater = Updater.shared
    @State private var auto = Updater.shared.autoCheck

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(Theme.separator).frame(width: 0.5)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(branded: page.title).font(Theme.font(17, .bold)).foregroundStyle(Theme.textStrong).padding(.bottom, 6)
                    content
                }
                .padding(.horizontal, 22).padding(.vertical, 18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(page)
        }
        .overlay {
            // Suppression d'un compte demandée dans Réglages › Comptes : confirmée sur toute la fenêtre.
            if let account = model.settingsRemoval {
                ConfirmDialog(
                    title: L("remove.title"), message: account.emailAddress + "\n\n" + L("remove.message"),
                    confirm: L("remove.confirm"), cancel: L("remove.cancel"),
                    onConfirm: { model.settingsRemoval = nil; Task { await model.removeAccount(account) } },
                    onCancel: { model.settingsRemoval = nil })
            }
        }
        .frame(width: 760, height: 540)
        .font(Theme.font(13))
        .foregroundStyle(Theme.text)
        .background(Theme.bg)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Self.families, id: \.title) { family in
                Text(L(family.title)).font(Theme.font(10.5, .semibold)).foregroundStyle(Theme.textMuted)
                    .padding(.horizontal, 8).padding(.top, 10).padding(.bottom, 3)
                ForEach(family.pages, id: \.self) { item in
                    Button { page = item } label: {
                        HStack(spacing: 9) {
                            Tile(symbol: item.symbol, color: item.color, size: 20, meaningful: true, maxSize: 22)
                            Text(branded: item.title).font(Theme.font(12.5, page == item ? .semibold : .regular))
                                .foregroundStyle(page == item ? Theme.textStrong : Theme.text).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8).frame(height: 30)
                        .background(RoundedRectangle(cornerRadius: Theme.R.button, style: .continuous).fill(page == item ? Theme.selected : .clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(page == item ? .isSelected : [])
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(width: 206)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.panel)
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .appearance: appearanceRows
        case .colors: VStack(spacing: 0) { ColorSettingsRows() }.surface(Theme.card, radius: Theme.R.panel)
        case .modes: ModeSettingsTab()
        case .sending: SendingSettingsTab()
        case .labels: LabelSoundSettingsTab()
        case .filtering: FilterSettingsTab()
        case .blocked: BlockedSendersTab()
        case .sorting: SortingSettingsTab()
        case .accounts: AccountsSettingsTab()
        case .notifications: NotificationSettingsTab()
        case .agent: AgentSettingsTab()
        case .app: appRows
        }
    }

    private var appearanceRows: some View {
        VStack(spacing: 0) {
            row {
                Text(L("appearance.theme"))
                Spacer()
                Segmented(options: Appearance.allCases, selection: appearance, label: { $0.label }, onSelect: { appearance = $0; $0.apply() })
            }
            divider
            row {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("layout.title"))
                    Text(L("layout.help")).font(Theme.font(11)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Segmented(options: LayoutChoice.allCases, selection: LayoutPrefs.shared.choice, label: { $0.label },
                          onSelect: { LayoutPrefs.shared.choice = $0 })
            }
            divider
            row {
                Text(L("icons.size"))
                Spacer()
                Segmented(options: IconSize.allCases, selection: IconPrefs.shared.size, label: { $0.label },
                          onSelect: { IconPrefs.shared.size = $0 })
            }
            divider
            row {
                Text(L("thread.group"))
                Spacer()
                Toggle(L("thread.group"), isOn: Binding(get: { model.groupThreads }, set: { model.groupThreads = $0 }))
                    .labelsHidden().toggleStyle(.switch).tint(ColorStyle.switchTint)
            }
            divider
            row {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("colors.paper"))
                    Text(L("colors.paper.help")).font(Theme.font(11)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Segmented(options: PaperChoice.allCases, selection: ColorPrefs.shared.paper, label: { L("colors.paper.\($0.rawValue)") },
                          onSelect: { ColorPrefs.shared.paper = $0 })
            }
            divider
            row {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("att.previews.title"))
                    Text(L("att.previews.help")).font(Theme.font(11)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Segmented(options: AttachmentPreviewStyle.allCases, selection: AttachmentPrefs.shared.style, label: { $0.label },
                          onSelect: { AttachmentPrefs.shared.style = $0 })
            }
        }
        .surface(Theme.card, radius: Theme.R.panel)
    }

    /// Page « MAiLS » : client par défaut, pastille quand l'appli est quittée, mises à jour.
    private var appRows: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(spacing: 0) { DefaultClientRows() }.surface(Theme.card, radius: Theme.R.panel)
            group(L("badge.group")) { badgeRows }
            group(L("upd.title")) {
                row {
                    Text(L("upd.autoShort"))
                    Spacer()
                    Toggle(L("upd.autoShort"), isOn: $auto)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(ColorStyle.switchTint)
                        .onChange(of: auto) { _, on in updater.autoCheck = on }
                }
                if case .available(let version) = updater.state {
                    divider
                    row {
                        Text(L("upd.available", version))
                        Spacer()
                        Button(L("upd.downloadShort")) { Task { await updater.download() } }.buttonStyle(FlatButtonStyle(kind: .primary))
                    }
                }
                divider
                row {
                    Text(branded: status).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 12)
                    Button(L("upd.check")) { Task { await updater.check() } }
                        .buttonStyle(FlatButtonStyle())
                        .disabled(updater.state == .checking || updater.state == .downloading)
                }
            }
        }
    }

    private var status: String {
        switch updater.state {
        case .idle, .available: L("upd.version", updater.currentVersion)
        case .checking: L("upd.checking")
        case .upToDate: L("upd.uptodate", updater.currentVersion)
        case .downloading: L("upd.downloading")
        case .ready(let v): L("upd.ready", v)
        case .failed(let e): L("upd.failed", e)
        }
    }

    @ViewBuilder private var badgeRows: some View {
        let badge = BackgroundBadge.shared
        row {
            VStack(alignment: .leading, spacing: 1) {
                Text(L("badge.enable"))
                Text(L("badge.enable.hint")).font(Theme.font(11)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Toggle(L("badge.enable"), isOn: Binding(get: { badge.enabled }, set: { badge.setEnabled($0) }))
                .labelsHidden().toggleStyle(.switch).tint(ColorStyle.switchTint)
        }
        .onAppear { badge.refresh() }
        if badge.enabled {
            divider
            row {
                Text(L("badge.interval"))
                Spacer()
                Segmented(options: BackgroundBadge.intervals, selection: badge.interval, label: { L("badge.minutes", $0) },
                          onSelect: { badge.interval = $0 })
            }
        }
        if badge.needsApproval {
            divider
            row {
                Text(L("badge.denied")).foregroundStyle(Theme.warning)
                Spacer()
                Button(L("notify.openSystem")) { badge.openSystemSettings() }.buttonStyle(FlatButtonStyle())
            }
        }
        if badge.badgeHidden {
            divider
            row {
                Text(L("badge.hidden")).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(L("notify.activate")) { Notifier.shared.activate() }.buttonStyle(FlatButtonStyle())
            }
        }
        if let error = badge.error {
            divider
            row { Text(error).font(Theme.font(11)).foregroundStyle(Theme.warning); Spacer() }
        }
    }

    private var divider: some View { Rectangle().fill(Theme.separator).frame(height: 0.5) }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(Theme.font(12, .semibold)).foregroundStyle(Theme.textMuted).padding(.horizontal, 8)
            VStack(spacing: 0, content: content)
                .surface(Theme.card, radius: Theme.R.panel)
        }
        .padding(.top, 8)
    }

    private func row<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12, content: content)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .frame(minHeight: 46)
    }
}

/// Réglages › Comptes. La feuille d'ajout s'ouvre sur la fenêtre principale.
struct AccountsSettingsTab: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            VStack(spacing: 0) {
                ForEach(model.accounts, id: \.secretKey) { account in
                    HStack(spacing: 12) {
                        Circle().fill(model.color(of: account)).frame(width: 10, height: 10)
                        let oauth = provider(of: account)
                        let revoked = oauth != nil && isRevoked(account)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(account.emailAddress)
                            if revoked, let oauth {
                                Text(account.label + " · " + L("accounts.oauth.revoked", oauth.displayName)).font(Theme.font(11)).foregroundStyle(Theme.warning)
                            } else {
                                Text(account.label + " · " + (oauth.map { L("accounts.oauth", $0.displayName) } ?? account.host))
                                    .font(Theme.font(11)).foregroundStyle(Theme.textMuted)
                            }
                        }
                        Spacer(minLength: 12)
                        Button(L("accounts.remove")) { model.settingsRemoval = account }.buttonStyle(FlatButtonStyle())
                        if revoked {
                            Button(L("accounts.reconnect")) { open(account) }.buttonStyle(FlatButtonStyle(kind: .primary))
                        } else {
                            Button(L("accounts.edit")) { open(account) }.buttonStyle(FlatButtonStyle())
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 46)
                    Rectangle().fill(Theme.separator).frame(height: 0.5)
                }
                HStack {
                    Button(L("menu.addAccount")) { open(nil) }.buttonStyle(FlatButtonStyle(kind: .primary))
                    Spacer()
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
            }
            .surface(Theme.card, radius: Theme.R.panel)
        }
        .padding(.top, 8)
    }

    /// Compte relié par la page de Google ou de Microsoft.
    private func provider(of account: AccountConfig) -> OAuthProvider? {
        ((try? model.secrets.password(for: account.secretKey)) ?? nil).flatMap(OAuthCredential.decode)?.provider
    }

    private func isRevoked(_ account: AccountConfig) -> Bool {
        guard let id = account.id, case .authFailed(let detail) = model.states[id] else { return false }
        return detail == OAuthCredential.revokedDetail
    }

    private func open(_ account: AccountConfig?) {
        model.editedAccount = account
        model.setupError = nil
        openWindow(id: "main")
        model.showSetup = true
    }
}

