import MAiLSCore
import SwiftUI

/// Réglages, onglet « Agent » (maquette `maquettes/signatures_design.html`).
struct AgentSettingsTab: View {
    @Environment(AppModel.self) private var app
    @State private var choosingFolders = false
    @State private var filter = ""
    /// « Tout révoquer » demande une seconde pression.
    @State private var confirmingRevoke = false
    private var agent: AgentModel { app.agent }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            group(L("agent.title")) {
                toggle("agent.enable", \.enabled)
                if let error = agent.error {
                    divider
                    row { Text(L("agent.error", error)).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                group(L("agent.rights")) {
                    toggle("agent.read", \.read)
                    divider
                    toggle("agent.organize", \.organize)
                    divider
                    toggle("agent.confirm", \.confirm)
                    divider
                    row {
                        Text(L("agent.folders"))
                        Spacer()
                        Button(foldersSummary) { choosingFolders = true }.buttonStyle(FlatButtonStyle())
                            .popover(isPresented: $choosingFolders, arrowEdge: .bottom) { folderList }
                    }
                    divider
                    row {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(L("agent.shared.title"))
                            Text(L("agent.shared.detail")).font(Theme.font(11)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 12)
                        Pill(text: L("agent.shared.count", agent.shared.count), color: Theme.textMuted)
                        Button(L("agent.shared.clear")) { agent.unshareAll() }.buttonStyle(FlatButtonStyle()).disabled(agent.shared.isEmpty)
                    }
                    divider
                    row {
                        Text(L("agent.never.title"))
                        Spacer()
                        Pill(text: L("agent.never"), color: Theme.textMuted)
                    }
                }
                group(L("agent.connect")) {
                    row {
                        Text(agent.command.replacingOccurrences(of: agent.token.isEmpty ? "\0" : agent.token, with: "••••••••"))
                            .font(.system(size: 11.5, design: .monospaced))
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .rounded(Theme.sunken, radius: Theme.R.button)
                        Button(L("agent.copy")) { agent.copyCommand() }.buttonStyle(FlatButtonStyle()).disabled(agent.token.isEmpty)
                    }
                    divider
                    row {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(L("agent.key.title"))
                            Text(agent.token.isEmpty ? L("agent.key.none") : L("agent.key.some", String(agent.token.prefix(6))))
                                .font(Theme.font(11)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 12)
                        if confirmingRevoke {
                            Button(L("remove.cancel")) { confirmingRevoke = false }.buttonStyle(FlatButtonStyle())
                            Button(L("agent.revoke.confirm")) { confirmingRevoke = false; agent.revoke() }.buttonStyle(FlatButtonStyle(kind: .destructive))
                        } else {
                            Button(L("agent.key.copy")) { agent.copyKey() }.buttonStyle(FlatButtonStyle()).disabled(agent.token.isEmpty)
                            Button(L("agent.key.new")) { agent.renewKey() }.buttonStyle(FlatButtonStyle())
                            Button(L("agent.revoke")) { confirmingRevoke = true }.buttonStyle(FlatButtonStyle())
                        }
                    }
                    if let notice = agent.notice {
                        divider
                        row {
                            Label(notice, systemImage: "checkmark.circle").font(Theme.font(12)).foregroundStyle(Theme.text)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                        }
                    }
                }
                group(L("agent.journal")) {
                    if agent.journal.isEmpty { row { Text(L("agent.journal.empty")).foregroundStyle(Theme.textMuted); Spacer() } }
                    ForEach(agent.journal.prefix(3)) { event in
                        row {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(event.title).lineLimit(1)
                                Text(event.date.formatted(date: .omitted, time: .shortened)).font(Theme.font(11)).foregroundStyle(Theme.textMuted)
                            }
                            Spacer()
                            Pill(text: L("agent.outcome.\(event.outcome.rawValue)"), color: event.outcome == .allowed ? Theme.textMuted : Theme.warning)
                        }
                    }
                }
            }
            .disabled(!agent.permissions.enabled)
            .opacity(agent.permissions.enabled ? 1 : 0.4)
            Text(L("agent.warning")).font(Theme.font(11)).foregroundStyle(Theme.textMuted)
                .padding(.horizontal, 8).padding(.top, 4).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var visible: [FolderSummary] { app.folders.filter(agent.permissions.isVisible) }

    private var foldersSummary: String {
        let names = visible.prefix(2).map(\.displayPath).joined(separator: ", ")
        if visible.isEmpty { return L("agent.folders.none") }
        return visible.count > 2 ? L("agent.folders.more", names, visible.count - 2) : names
    }

    private var folderList: some View {
        let shown = app.folders.filter { filter.isEmpty || $0.displayPath.localizedStandardContains(filter) }
            .sorted { $0.displayPath.localizedStandardCompare($1.displayPath) == .orderedAscending }
        return VStack(alignment: .leading, spacing: 8) {
            TextField(L("agent.folders.search"), text: $filter).textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(shown) { folder in
                        Toggle(folder.displayPath, isOn: Binding(
                            get: { agent.permissions.isVisible(folder) },
                            set: { on in
                                var chosen = Set(visible.map(\.path))
                                if on { chosen.insert(folder.path) } else { chosen.remove(folder.path) }
                                agent.permissions.folders = chosen
                            }))
                        .toggleStyle(.checkbox)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
        .frame(width: 320, height: 320)
    }

    private func described(_ key: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(L("\(key).title"))
            Text(branded: L("\(key).detail")).font(Theme.font(11)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func toggle(_ key: String, _ path: WritableKeyPath<AgentPermissions, Bool>) -> some View {
        row {
            described(key)
            Spacer(minLength: 12)
            Toggle(L("\(key).title"), isOn: Binding(get: { agent.permissions[keyPath: path] }, set: { agent.permissions[keyPath: path] = $0 }))
                .labelsHidden().toggleStyle(.switch).tint(ColorStyle.switchTint)
        }
    }

    private var divider: some View { Rectangle().fill(Theme.separator).frame(height: 0.5) }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(Theme.font(12, .semibold)).foregroundStyle(Theme.textMuted).padding(.horizontal, 8)
            VStack(spacing: 0, content: content).surface(Theme.card, radius: Theme.R.panel)
        }
        .padding(.top, 8)
    }

    private func row<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12, content: content).padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 46)
    }
}
