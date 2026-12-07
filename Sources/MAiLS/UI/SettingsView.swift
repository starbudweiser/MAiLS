import MAiLSCore
import SwiftUI

/// Réglages (⌘,) : sept onglets.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    private enum Tab: String, CaseIterable { case general, modes, accounts, sending, labels, filtering, blocked, sorting, notifications, agent }
    @State private var tab = Tab.general
    @State private var appearance = Appearance.saved
    @State private var updater = Updater.shared
    @State private var auto = Updater.shared.autoCheck

    var body: some View {
        VStack(spacing: 8) {
            Segmented(options: Tab.allCases, selection: tab, label: { L("settings.tab.\($0.rawValue)") }, onSelect: { tab = $0 })
            switch tab {
            case .general: general
            case .modes: ModeSettingsTab()
            case .accounts: AccountsSettingsTab()
            case .sending: SendingSettingsTab()
            case .labels: LabelSoundSettingsTab()
            case .filtering: FilterSettingsTab()
            case .blocked: BlockedSendersTab()
            case .sorting: SortingSettingsTab()
            case .notifications: NotificationSettingsTab()
            case .agent: AgentSettingsTab()
            }
        }
        .padding(20)
        .frame(width: 920, alignment: .top)
        .font(Theme.font(13))
        .foregroundStyle(Theme.text)
        .background(Theme.bg)
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 8) {
            group(L("appearance.title")) {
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
            }
            group(L("colors.title")) { ColorSettingsRows() }
            group(L("default.group")) { DefaultClientRows() }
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
                        VStack(alignment: .leading, spacing: 1) {
                            Text(account.emailAddress)
                            Text(account.label + " · " + account.host).font(Theme.font(11)).foregroundStyle(Theme.textMuted)
                        }
                        Spacer(minLength: 12)
                        Button(L("accounts.edit")) { open(account) }.buttonStyle(FlatButtonStyle())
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
            Text(L("accounts.removeHint")).font(Theme.font(11)).foregroundStyle(Theme.textMuted).padding(.horizontal, 8)
        }
        .padding(.top, 8)
    }

    private func open(_ account: AccountConfig?) {
        model.editedAccount = account
        model.setupError = nil
        openWindow(id: "main")
        model.showSetup = true
    }
}

