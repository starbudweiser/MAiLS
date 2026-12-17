import AppKit
import MAiLSCore
import QuickLook
import SwiftUI

/// Fenêtre Flat Round : fond, panneau latéral posé, barre d'outils en capsules, carte de contenu (liste et lecture).
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var model = model
        ZStack(alignment: .topLeading) {
            Theme.bg
            WindowDragArea().frame(height: model.inMode ? 52 : Theme.M.cardTop)
            // Le courrier reste dessous : le module Signatures glisse par-dessus depuis la droite, puis repart.
            Group { if model.inMode { ModeRoot() } else { content } }
                .allowsHitTesting(!model.showSignatures)
                .accessibilityHidden(model.showSignatures)
            ZStack {
                if model.showSignatures {
                    SignaturesView()
                        .background(Theme.bg.contentShape(Rectangle()))
                        .compositingGroup()
                        .shadow(color: .black.opacity(0.35), radius: 24)
                        .transition(.move(edge: .trailing))
                }
            }
            .animation(reduceMotion ? nil : .timingCurve(0.32, 0.72, 0, 1, duration: 0.42), value: model.showSignatures)
            if model.showRemoveConfirmation {
                ConfirmDialog(
                    title: L("remove.title"), message: (model.account.map { $0.emailAddress + "\n\n" } ?? "") + L("remove.message"), confirm: L("remove.confirm"), cancel: L("remove.cancel"),
                    onConfirm: { model.showRemoveConfirmation = false; Task { await model.removeAccount() } },
                    onCancel: { model.showRemoveConfirmation = false })
            }
            if let event = model.agent.pending {
                ConfirmDialog(
                    title: L("agent.ask.title"), message: event.title, confirm: L("agent.ask.allow"), cancel: L("agent.ask.deny"),
                    onConfirm: { model.agent.answer(true) }, onCancel: { model.agent.answer(false) })
            }
            if !model.inMode { MovedToast().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom) }
            ModeToastView().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            ExportedToast().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            if model.sorting.picking { MoveSheet() }
            if model.exporting { PDFExportSheet() }
            SentToast().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            // Dans le Flux et Personnes, le bandeau passe au-dessus des boutons du bas.
            SendBanner().padding(.bottom, model.modes.current == .flux || model.modes.current == .people ? 52 : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            // Le panneau d'écriture glisse depuis la droite ; le courrier reste lisible à gauche.
            ZStack {
                if model.compose.isOpen {
                    let vertical = LayoutPrefs.shared.vertical && !model.inMode
                    ComposeSheet(vertical: vertical).transition(.move(edge: vertical ? .bottom : .trailing))
                }
            }
            .animation(reduceMotion ? nil : .timingCurve(0.32, 0.72, 0, 1, duration: 0.38), value: model.compose.isOpen)
            if let received = model.mailto { MailtoSheet(link: received.link, url: received.url) }
            if let request = model.blockRequest { BlockSheet(request: request).id(request.id) }
            if model.showPalette { PaletteView() }
            if let mode = model.modes.explaining { ModeExplainer(mode: mode) }
            if model.pickingSnooze { SnoozeSheet() }
            if let request = model.confirmingUnsubscribe { UnsubscribeSheet(request: request) }
            if let role = model.pendingBulkRole {
                ConfirmDialog(
                    title: L("bulk.title", model.bulk.count), message: L("bulk.message"), confirm: L("bulk.confirm"), cancel: L("remove.cancel"),
                    onConfirm: { model.moveBulk(toRole: role, confirmed: true) }, onCancel: { model.pendingBulkRole = nil })
            }
            if let request = model.pendingDelete {
                ConfirmDialog(
                    title: request.emptying.map { L("delete.empty.title.\($0)") } ?? L("delete.title", request.count),
                    message: L("delete.message", request.count), confirm: L("delete.confirm"), cancel: L("remove.cancel"),
                    onConfirm: { model.deleteForever() }, onCancel: { model.pendingDelete = nil })
            }
            if let request = model.folderCreation { NewFolderSheet(request: request).id(request.id) }
            if let folder = model.pendingFolderDelete {
                ConfirmDialog(
                    title: L("folder.delete.title", folder.displayPath), message: L("folder.delete.message"),
                    confirm: L("delete.confirm"), cancel: L("remove.cancel"),
                    onConfirm: { model.deleteFolder() }, onCancel: { model.pendingFolderDelete = nil })
            }
            if let refs = model.pendingCodeSave {
                ConfirmDialog(
                    title: L("att.code.title"), message: L("att.code.message"), confirm: L("att.save"), cancel: L("remove.cancel"),
                    onConfirm: { model.save(refs, confirmed: true) }, onCancel: { model.pendingCodeSave = nil })
            }
            if let detail = model.actionFailure {
                ConfirmDialog(
                    title: L("action.failed.title"), message: L("action.failed.message", detail), confirm: L("action.failed.ok"), cancel: nil,
                    onConfirm: { model.actionFailure = nil }, onCancel: { model.actionFailure = nil }, kind: .primary)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .onGeometryChange(for: CGSize.self, of: { $0.size }) { LayoutPrefs.shared.window = $0 }
        .background(WindowConfigurator(sidebarHidden: model.sidebarHidden, modeHeader: model.inMode))
        .quickLookPreview($model.previewURL)
        .sheet(isPresented: $model.showSetup) {
            AccountSetupView().presentationBackground(Theme.floating).presentationCornerRadius(Theme.R.sheet)
        }
        .task {
            Notifier.shared.openMain = { openWindow(id: "main") }
            KeyMonitor.install(model)
            await model.start()
        }
        .onOpenURL { url in if let link = Mailto(url) { model.receive(link, url: url) } }
    }

    private var content: some View {
        let hidden = model.sidebarHidden
        let leading = hidden ? Theme.M.margin : Theme.M.margin * 2 + Theme.M.panelWidth
        return ZStack(alignment: .topLeading) {
            // Le panneau glisse hors de la fenêtre (un décalage, pas une largeur) ; la carte suit avec le même ressort.
            SidebarView()
                .environment(\.colorZone, .sidebar)
                .frame(width: Theme.M.panelWidth)
                .padding([.leading, .top, .bottom], Theme.M.margin)
                .offset(x: hidden ? -(Theme.M.panelWidth + Theme.M.margin * 2) : 0)
                .accessibilityHidden(hidden)
                .disabled(hidden)
            VStack(spacing: Theme.M.margin) {
                ToolbarRow().padding(.leading, hidden ? LayoutPrefs.shared.lightsRoom(88) : 0)
                if model.showsOutbox { OutboxView() } else if model.attachmentsShown { AttachmentsBox() } else { ContentCard() }
            }
            .padding(.leading, leading)
            .padding([.top, .trailing, .bottom], Theme.M.margin)
        }
        .animation(.spring(response: 0.38, dampingFraction: 1), value: hidden)
    }
}

/// Capsules du haut : dossier ouvert (et son chemin), état de la synchro, recherche, actualisation.
private struct ToolbarRow: View {
    @Environment(AppModel.self) private var model
    @FocusState private var searchFocused: Bool

    /// Disposition verticale dans une fenêtre étroite : « Écrire », Signatures en tuile seule, recherche plus courte.
    private var compact: Bool {
        let layout = LayoutPrefs.shared
        let leading = model.sidebarHidden ? Theme.M.margin + LayoutPrefs.shared.lightsRoom(88) : Theme.M.margin * 2 + Theme.M.panelWidth
        return layout.vertical && layout.window.width - leading - Theme.M.margin < LayoutPrefs.compactToolbar
    }

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 10) {
            if model.sidebarHidden {
                // Même nom et même bouton sans cadre que dans le panneau, groupés, un peu à l'écart des capsules.
                HStack(spacing: 6) {
                    AppName()
                    IconButton(symbol: "sidebar.left", label: L("sidebar.show"), size: 30, radius: Theme.R.button, fill: nil) {
                        model.toggleSidebar()
                    }
                }
                .padding(.trailing, 6)
            }
            if let folder = model.selectedFolder {
                FolderCapsule(folder: folder).layoutPriority(1)
            } else if let box = model.box {
                HStack(spacing: 10) {
                    Tile(symbol: box.symbol, color: box.color, size: 28, maxSize: Theme.M.toolbarHeight - 12)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(box.title).font(Theme.font(13, .semibold)).foregroundStyle(Theme.textStrong).fixedSize()
                        Text(L("sidebar.allAccounts")).font(Theme.font(11)).foregroundStyle(Theme.textMuted)
                    }
                }
                .padding(.leading, 8).padding(.trailing, 16)
                .frame(height: Theme.M.toolbarHeight)
                .surface(Theme.panel, radius: Theme.R.capsule)
            } else if let role = model.unified {
                HStack(spacing: 10) {
                    Tile(symbol: role == .inbox ? "tray.2" : "paperplane", color: role == .inbox ? Theme.blue : Theme.green, size: 28, maxSize: Theme.M.toolbarHeight - 12)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L("folder.\(role.rawValue)")).font(Theme.font(13, .semibold)).foregroundStyle(Theme.textStrong)
                        Text(L("sidebar.allAccounts")).font(Theme.font(11)).foregroundStyle(Theme.textMuted)
                    }
                }
                .padding(.leading, 8).padding(.trailing, 16)
                .frame(height: Theme.M.toolbarHeight)
                .surface(Theme.panel, radius: Theme.R.capsule)
            }
            HStack(spacing: 6) {
                Button { model.writeMessage() } label: { Label(L("compose.new"), systemImage: "square.and.pencil") }
                    .buttonStyle(FlatButtonStyle(kind: .primary)).fixedSize().help(L("compose.new") + " (⌘N)")
                IconButton(symbol: "arrowshape.turn.up.left", label: L("compose.reply"), size: 34, radius: Theme.R.button, fill: Theme.control) {
                    model.answer(.reply)
                }
                .disabled(!model.canAnswer)
            }
            .padding(5)
            .surface(Theme.panel, radius: Theme.R.capsule)
            Spacer(minLength: 0)
            Button { model.openSignatures() } label: {
                HStack(spacing: 8) {
                    Tile(symbol: "signature", color: Brand.logoColor, size: 28, maxSize: Theme.M.toolbarHeight - 12)
                    if !compact { Text(L("sig.title")).font(Theme.font(13, .semibold)).foregroundStyle(Theme.textStrong).fixedSize() }
                }
                .padding(.leading, 8).padding(.trailing, compact ? 8 : 14)
                .frame(height: Theme.M.toolbarHeight)
                .surface(Theme.panel, radius: Theme.R.capsule)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L("sig.open.help"))
            .accessibilityLabel(L("sig.title"))
            SyncPill().layoutPriority(1)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.textMuted).accessibilityHidden(true)
                TextField(L("toolbar.search"), text: $model.searchText)
                    .textFieldStyle(.plain)
                    .foregroundStyle(Theme.textStrong)
                    .focused($searchFocused)
                    .onKeyPress(.escape) { model.searchText = ""; searchFocused = false; return .handled }
                if model.searchText.isEmpty {
                    Text("⌘F").font(Theme.font(12)).foregroundStyle(Theme.textMuted).accessibilityHidden(true)
                } else {
                    Button { model.searchText = "" } label: { Image(systemName: "xmark").foregroundStyle(Theme.textMuted) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L("toolbar.clearSearch"))
                }
            }
            .font(Theme.font(13))
            .padding(.horizontal, 12)
            .frame(minWidth: 110, idealWidth: compact ? 170 : 260, maxWidth: compact ? 170 : 260)
            .frame(height: 36)
            .surface(Theme.panel, radius: Theme.R.capsule)
            .overlay(RoundedRectangle(cornerRadius: Theme.R.capsule, style: .continuous)
                .strokeBorder(searchFocused ? Theme.accent : .clear, lineWidth: 2).allowsHitTesting(false))
            .help(L("search.placeholder"))
            .onChange(of: model.focusSearchTick) { searchFocused = true }
            IconButton(symbol: "arrow.clockwise", label: L("menu.refresh")) { model.refresh() }
        }
        .frame(height: Theme.M.toolbarHeight)
    }
}

/// « MAiLS » en haut de la fenêtre : dans le panneau, ou en tête de la barre d'outils quand il est masqué.
struct AppName: View {
    var body: some View {
        Text(branded: Brand.name).font(Theme.font(15, .bold)).foregroundStyle(Theme.textStrong).fixedSize()
            .allowsHitTesting(false)
    }
}

/// Nom du dossier ouvert, sa tuile, et sous le nom les compteurs ou le chemin (chaque niveau qui est un dossier se clique).
private struct FolderCapsule: View {
    @Environment(AppModel.self) private var model
    let folder: FolderSummary

    var body: some View {
        HStack(spacing: 10) {
            Tile(symbol: model.smartFilter?.symbol ?? FolderLook.symbol(folder),
                 color: model.smartFilter?.color ?? FolderLook.color(folder), size: 28, maxSize: Theme.M.toolbarHeight - 12)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.smartFilter?.title ?? model.displayName(for: folder)).font(Theme.font(13, .semibold)).foregroundStyle(Theme.textStrong).lineLimit(1)
                HStack(spacing: 4) {
                    crumbs
                    Text(counts).lineLimit(1).fixedSize()
                }
                .font(Theme.font(11))
                .foregroundStyle(Theme.textMuted)
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 16)
        .frame(height: Theme.M.toolbarHeight)
        .surface(Theme.panel, radius: Theme.R.capsule)
        .help(folder.role == nil ? folder.displayPath : model.displayName(for: folder))
    }

    @ViewBuilder private var crumbs: some View {
        if folder.role == nil {
            let parents = Array(FolderTree.breadcrumb(for: folder).dropLast())
            let shown = Array(parents.suffix(2))
            if parents.count > shown.count { Text("… ›").accessibilityHidden(true) }
            ForEach(Array(shown.enumerated()), id: \.offset) { index, crumb in
                if index > 0 { Text("›").accessibilityHidden(true) }
                if let target = model.folder(atPath: crumb.path) {
                    Button { model.selectFolder(target.id) } label: { Text(crumb.name).foregroundStyle(Theme.accent).lineLimit(1) }
                        .buttonStyle(.plain)
                } else {
                    Text(crumb.name).lineLimit(1)
                }
            }
            if !parents.isEmpty { Text("·").accessibilityHidden(true) }
        }
    }

    private var counts: String {
        switch model.smartFilter {
        case .ad: return L("toolbar.counts", model.filterStats.ads.formatted()) + " "
            + L("filter.counts.senders", model.filterStats.adSenders.formatted())
        case .suspect: return L("toolbar.counts", model.filterStats.suspects.formatted())
        default: break
        }
        guard folder.countsKnown else { return "" }
        let total = folder.messageCount.formatted()
        return folder.unreadCount > 0 && folder.role != nil
            ? L("toolbar.counts", total) + " · " + L("toolbar.unread", folder.unreadCount.formatted()) : L("toolbar.counts", total)
    }
}

/// État de la synchro : toujours une pastille ET des mots.
private struct SyncPill: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let (color, text) = content {
            // Un état court s'affiche toujours en entier ; un long détail d'erreur se coupe avant de pousser le reste.
            Pill(text: text, color: color, dot: true)// Seul « À jour » reste d'une pièce : un état long ne doit jamais élargir la fenêtre.
                .fixedSize(horizontal: isOnline, vertical: false)
                .help(text).layoutPriority(text.count < 40 ? 2 : 0)
        }
    }

    private var isOnline: Bool { if case .online = model.syncState { true } else { false } }

    private var content: (Color, String)? {
        switch model.syncState {
        case .stopped: return nil
        case .needsPassword: return (Theme.warning, L("status.needsPassword"))
        case .connecting: return (Theme.warning, L("status.connecting"))
        case .syncing(let path, let fetched): return (Theme.warning, L("status.syncing", model.displayName(forPath: path), fetched))
        case .online: return (Theme.success, L("status.online"))
        case .offline(let detail): return (Theme.warning, L("status.offline", detail))
        case .authFailed: return (Theme.danger, L("status.authFailed"))
        }
    }
}

/// Carte de contenu : liste des messages (largeur réglable à la souris) et lecture.
private struct ContentCard: View {
    @AppStorage("listWidth") private var storedWidth = Double(Theme.M.listDefault)
    @State private var dragStart: Double?

    var body: some View {
        Group {
            if LayoutPrefs.shared.vertical { VerticalCard() } else { classic }
        }
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Theme.R.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.R.panel, style: .continuous)
            .strokeBorder(Theme.separator, lineWidth: 0.5).allowsHitTesting(false))
    }

    private var classic: some View {
        GeometryReader { zone in
            let maxList = max(Theme.M.listMin, min(Theme.M.listMax, zone.size.width - Theme.M.readerMin))
            let width = min(max(CGFloat(storedWidth), Theme.M.listMin), maxList)
            HStack(spacing: 0) {
                MessageColumn().frame(width: width)
                Rectangle().fill(Theme.separator).frame(width: 0.5)
                    .overlay {
                        Color.clear.frame(width: 9).contentShape(Rectangle())
                            .pointerStyle(.columnResize)
                            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                                .onChanged { drag in
                                    let start = dragStart ?? Double(width)
                                    dragStart = start
                                    storedWidth = min(max(start + drag.translation.width, Theme.M.listMin), maxList)
                                }
                                .onEnded { _ in dragStart = nil })
                    }
                    .zIndex(1)
                ReaderView().frame(maxWidth: .infinity)
            }
        }
    }
}

/// Disposition verticale (maquette `maquettes/affichage_vertical.html`, A) : la liste au-dessus, sur toute la largeur, le lecteur dessous.
/// Pendant l'écriture, la liste se replie en une ligne et le panneau d'écriture monte sous le message.
private struct VerticalCard: View {
    @Environment(AppModel.self) private var model
    @AppStorage("listShare") private var storedShare = LayoutPrefs.listShareDefault
    @State private var dragStart: Double?
    /// Pendant l'écriture : la ligne repliée rouvre la liste à la place du message.
    @State private var listDuringWriting = false

    var body: some View {
        GeometryReader { zone in
            let height = zone.size.height
            if model.compose.isOpen {
                VStack(spacing: 0) {
                    foldedRow
                    Group {
                        if listDuringWriting { MessageColumn(wide: true) } else { ReaderView().environment(\.centeredReader, true) }
                    }
                    .frame(height: LayoutPrefs.writingReaderHeight(card: height))
                    Spacer(minLength: 0)
                }
            } else {
                let maxList = max(LayoutPrefs.listMinHeight, height - LayoutPrefs.readerMinHeight)
                let list = min(max(CGFloat(storedShare) * height, LayoutPrefs.listMinHeight), maxList)
                VStack(spacing: 0) {
                    MessageColumn(wide: true).frame(height: list)
                    handle(height: height, maxList: maxList, list: list)
                    ReaderView().environment(\.centeredReader, true).frame(maxHeight: .infinity)
                }
            }
        }
        .onChange(of: model.compose.isOpen) { listDuringWriting = false }
    }

    /// Poignée entre la liste et le lecteur : règle la hauteur de la liste, retenue en proportion.
    private func handle(height: CGFloat, maxList: CGFloat, list: CGFloat) -> some View {
        Rectangle().fill(Theme.separator).frame(height: 0.5)
            .overlay {
                ZStack {
                    Color.clear.frame(height: 9).contentShape(Rectangle())
                    Capsule().fill(Theme.separator).frame(width: 36, height: 4).offset(y: 3)
                }
                .pointerStyle(.rowResize)
                .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        let start = dragStart ?? Double(list)
                        dragStart = start
                        let wanted = min(max(start + drag.translation.height, LayoutPrefs.listMinHeight), maxList)
                        storedShare = Double(wanted / max(height, 1))
                    }
                    .onEnded { _ in dragStart = nil })
                .accessibilityLabel(L("layout.handle"))
            }
            .zIndex(1)
    }

    private var listTitle: String {
        if let folder = model.selectedFolder { return model.displayName(for: folder) }
        if let box = model.box { return box.title }
        if let role = model.unified { return L("folder.\(role.rawValue)") }
        return ""
    }

    /// La liste repliée pendant l'écriture : un clic la montre à la place du message, un autre rend le message.
    private var foldedRow: some View {
        Button { listDuringWriting.toggle() } label: {
            HStack(spacing: 10) {
                Image(systemName: listDuringWriting ? "chevron.up" : "chevron.down")
                    .font(Theme.font(11, .semibold)).foregroundStyle(Theme.textMuted).accessibilityHidden(true)
                Text(listTitle).font(Theme.font(13, .semibold)).foregroundStyle(Theme.textStrong).lineLimit(1)
                Text(listDuringWriting ? L("layout.folded.back") : L("layout.folded")).font(Theme.font(12)).foregroundStyle(Theme.textMuted).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(height: LayoutPrefs.foldedListHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.separator).frame(height: 0.5) }
    }
}

extension AppModel {
    func displayName(forPath path: String) -> String {
        if let role = folders.first(where: { $0.path == path })?.role { return L("folder.\(role)") }
        return MailboxText.decode(path)
    }
}
