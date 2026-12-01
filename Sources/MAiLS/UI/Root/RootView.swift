import AppKit
import MAiLSCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            HeaderBar()
            HSplitView {
                SidebarView().frame(minWidth: 240, idealWidth: 300, maxWidth: 420)
                MessageColumn().frame(minWidth: 300, idealWidth: 360, maxWidth: 520)
                ReaderView().frame(minWidth: 480, maxWidth: .infinity).layoutPriority(1)
            }
        }
        .ignoresSafeArea(.container, edges: .top)  // l'en-tête remonte dans la barre de titre, à hauteur des boutons de fenêtre
        .background(Socle.C.bg)
        .background(WindowConfigurator())
        .sheet(isPresented: $model.showSetup) { AccountSetupView() }
        .alert(L("remove.title"), isPresented: $model.showRemoveConfirmation) {
            Button(L("remove.confirm"), role: .destructive) { Task { await model.removeAccount() } }
            Button(L("remove.cancel"), role: .cancel) {}
        } message: {
            Text(L("remove.message"))
        }
        .task { await model.start() }
    }
}

/// Bandeau de titre Socle (« Mix 2 ») : nom à droite des boutons de fenêtre ; synchro, recherche et actualisation au bout.
private struct HeaderBar: View {
    @Environment(AppModel.self) private var model
    @FocusState private var searchFocused: Bool

    var body: some View {
        @Bindable var model = model
        TitleBand(name: Brand.name) {
            StatusBadge().allowsHitTesting(false)
            TextField(L("search.placeholder"), text: $model.searchText)
                .textFieldStyle(.plain)
                .socle(Socle.T.body)
                .focused($searchFocused)
                .padding(.horizontal, Socle.M.space3)
                .frame(width: 300, height: WindowChrome.buttonHeight)
                .background(Socle.C.bgSunken, ignoresSafeAreaEdges: [])  // sinon le fond remonte jusqu'au bord de la fenêtre
                .overlay(Rectangle().stroke(searchFocused ? Socle.C.focusRing : .clear, lineWidth: 1))
                .foregroundStyle(Socle.C.textStrong)
                .onChange(of: model.focusSearchTick) { searchFocused = true }
            Button { model.refresh() } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(SocleButtonStyle(.secondary, height: WindowChrome.buttonHeight))
            .help(L("menu.refresh"))
            .accessibilityLabel(L("menu.refresh"))
        }
    }
}

/// État de la synchro : toujours une pastille ET des mots (jamais la couleur seule).
private struct StatusBadge: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let (color, text) = content {
            HStack(spacing: Socle.M.space1_5) {
                Circle().fill(color).frame(width: 7, height: 7).accessibilityHidden(true)
                Text(text).socle(Socle.T.meta).foregroundStyle(Socle.C.textMuted).lineLimit(1)
            }
            .frame(maxWidth: 360, alignment: .trailing)
        }
    }

    private var content: (Color, String)? {
        switch model.syncState {
        case .stopped: return nil
        case .needsPassword: return (Socle.C.warning, L("status.needsPassword"))
        case .connecting: return (Socle.C.warning, L("status.connecting"))
        case .syncing(let path, let fetched): return (Socle.C.warning, L("status.syncing", model.displayName(forPath: path), fetched))
        case .online: return (Socle.C.success, L("status.online"))
        case .offline(let detail): return (Socle.C.danger, L("status.offline", detail))
        case .authFailed: return (Socle.C.danger, L("status.authFailed"))
        }
    }
}

/// Réglages de la fenêtre : bandeau de titre Socle à la place de la barre de titre, centrée au premier affichage (règle Socle).
private struct WindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { ConfigView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class ConfigView: NSView {
        private var done = false
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, !done else { return }
            done = true
            WindowChrome.apply(window)
            window.minSize = NSSize(width: 1032, height: 640)
            window.setContentSize(NSSize(width: 1180, height: 760))
            window.socleCenter()
            DispatchQueue.main.async { [weak self] in self?.placeButtons() }
            for name in [NSWindow.didResizeNotification, NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                         NSWindow.didExitFullScreenNotification] {
                NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.placeButtons() }
                }
            }
        }

        private func placeButtons() {
            if let window { WindowChrome.placeButtons(window) }
        }
    }
}

extension AppModel {
    func displayName(forPath path: String) -> String {
        if let role = folders.first(where: { $0.path == path })?.role { return L("folder.\(role)") }
        return MailboxText.decode(path)
    }
}
