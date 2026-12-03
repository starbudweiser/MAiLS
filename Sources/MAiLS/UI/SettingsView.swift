import SwiftUI

/// Réglages (⌘,) : six onglets.
struct SettingsView: View {
    private enum Tab: String, CaseIterable { case general, sending, filtering, blocked, sorting, agent }
    @State private var tab = Tab.general
    @State private var appearance = Appearance.saved
    @State private var updater = Updater.shared
    @State private var auto = Updater.shared.autoCheck

    var body: some View {
        VStack(spacing: 8) {
            Segmented(options: Tab.allCases, selection: tab, label: { L("settings.tab.\($0.rawValue)") }, onSelect: { tab = $0 })
            switch tab {
            case .general: general
            case .sending: SendingSettingsTab()
            case .filtering: FilterSettingsTab()
            case .blocked: BlockedSendersTab()
            case .sorting: SortingSettingsTab()
            case .agent: AgentSettingsTab()
            }
        }
        .padding(20)
        .frame(width: 760, alignment: .top)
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
            }
            group(L("default.group")) { DefaultClientRows() }
            group(L("upd.title")) {
                row {
                    Text(L("upd.autoShort"))
                    Spacer()
                    Toggle(L("upd.autoShort"), isOn: $auto)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(Theme.green)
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
