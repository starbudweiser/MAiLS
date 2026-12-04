import MAiLSCore
import SwiftUI

/// « Autre dossier… » : tous les dossiers, filtrés à la frappe. Entrée choisit le premier.
struct MoveSheet: View {
    @Environment(AppModel.self) private var model
    @State private var filter = ""
    @FocusState private var focused: Bool

    private var shown: [FolderSummary] {
        model.destinations.filter { filter.isEmpty || model.shortName($0).localizedStandardContains(filter) || $0.displayPath.localizedStandardContains(filter) }
            .sorted { $0.displayPath.localizedStandardCompare($1.displayPath) == .orderedAscending }
    }

    var body: some View {
        SignatureSheet(title: L("sort.move.title"), subtitle: L("sort.move.subtitle"), width: 460, onClose: close) {
            TextField(L("agent.folders.search"), text: $filter)
                .modifier(CapsuleField(height: 34, focused: focused))
                .focused($focused)
                .onSubmit { if let first = shown.first { choose(first) } }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(shown) { folder in
                        Button { choose(folder) } label: {
                            Text(folder.role == nil ? folder.displayPath : model.displayName(for: folder))
                                .font(Theme.font(13)).foregroundStyle(Theme.textStrong).lineLimit(1).truncationMode(.middle)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 10).frame(height: 30)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 300)
            .padding(.vertical, 8)
            HStack {
                Spacer()
                Button(L("remove.cancel"), action: close).buttonStyle(FlatButtonStyle()).keyboardShortcut(.cancelAction)
            }
        }
        .onAppear { focused = true }
    }

    private func choose(_ folder: FolderSummary) {
        close()
        model.move(to: folder)
    }

    private func close() { model.sorting.picking = false }
}

/// « Déplacé dans… · Annuler » tant que le déplacement n'est pas parti.
struct MovedToast: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let moved = model.sorting.moved {
            HStack(spacing: 14) {
                Text(L("sort.moved", moved.name)).font(Theme.font(13)).foregroundStyle(Theme.textStrong).lineLimit(1)
                Button(L("sort.undo")) { model.undoMove() }.buttonStyle(FlatButtonStyle())
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .floatingSurface()
            .padding(.bottom, 20)
        }
    }
}

/// Réglages, onglet « Classement ».
struct SortingSettingsTab: View {
    @Environment(AppModel.self) private var app
    @State private var choosing = false
    @State private var filter = ""
    private var sorting: SortingState { app.sorting }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            group(L("sort.title")) {
                row {
                    described("sort.enable")
                    Spacer(minLength: 12)
                    Toggle(L("sort.enable.title"), isOn: Binding(get: { sorting.enabled }, set: { sorting.enabled = $0 }))
                        .labelsHidden().toggleStyle(.switch).tint(ColorStyle.switchTint)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                group(L("sort.learned")) {
                    row {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(sorting.stats.messages == 0 ? L("sort.nothing") : L("sort.stats", sorting.stats.messages, sorting.stats.folders))
                            Text(L("sort.stats.detail")).font(Theme.font(11)).foregroundStyle(Theme.textMuted)
                        }
                        Spacer()
                    }
                    divider
                    row {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L("sort.prelearn.title"))
                            Text(sorting.progress.map { L("sort.prelearn.progress", $0.done, $0.total) } ?? sorting.error ?? L("sort.prelearn.detail"))
                                .font(Theme.font(11)).foregroundStyle(sorting.error == nil ? Theme.textMuted : Theme.warning)
                                .monospacedDigit().fixedSize(horizontal: false, vertical: true)
                            if let progress = sorting.progress, progress.total > 0 {
                                ProgressView(value: Double(progress.done), total: Double(progress.total)).tint(Theme.accent)
                            }
                        }
                        Spacer(minLength: 12)
                        if sorting.progress == nil {
                            Button(L("sort.prelearn.start")) { app.startPrelearning() }.buttonStyle(FlatButtonStyle(kind: .primary))
                                .disabled(app.account == nil)
                        } else {
                            Button(L("sort.prelearn.stop")) { app.stopPrelearning() }.buttonStyle(FlatButtonStyle())
                        }
                    }
                    divider
                    row {
                        Text(L("sort.excluded"))
                        Spacer()
                        Button(L("sort.excluded.count", app.folders.filter { !sorting.proposes($0) }.count)) { choosing = true }
                            .buttonStyle(FlatButtonStyle())
                            .popover(isPresented: $choosing, arrowEdge: .bottom) { folderList }
                    }
                    divider
                    row {
                        Text(L("sort.reset"))
                        Spacer()
                        Button(L("sort.forget")) { app.forgetSorting() }.buttonStyle(FlatButtonStyle())
                    }
                }
            }
            .disabled(!sorting.enabled)
            .opacity(sorting.enabled ? 1 : 0.4)
        }
        .task { await app.refreshSortStats() }
    }

    /// Cochés : écartés des propositions.
    private var folderList: some View {
        let shown = app.folders.filter { filter.isEmpty || $0.displayPath.localizedStandardContains(filter) }
            .sorted { $0.displayPath.localizedStandardCompare($1.displayPath) == .orderedAscending }
        return VStack(alignment: .leading, spacing: 8) {
            TextField(L("agent.folders.search"), text: $filter).textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(shown) { folder in
                        Toggle(folder.displayPath, isOn: Binding(
                            get: { !sorting.proposes(folder) },
                            set: { out in
                                var set = Set(app.folders.filter { !sorting.proposes($0) }.map(\.path))
                                if out { set.insert(folder.path) } else { set.remove(folder.path) }
                                sorting.excluded = set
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
