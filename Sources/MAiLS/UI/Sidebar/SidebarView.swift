import MAiLSCore
import SwiftUI

/// Barre latérale : « Aller à un dossier » (⌘J), les dossiers principaux, les épinglés, puis l'arbre complet (une ligne par dossier).
struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @FocusState private var listFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                // Le nom sur l'axe des boutons de fenêtre (centre à 31 px du haut), 20 px après le bouton vert ;
                // en plein écran, sans boutons, aligné sur les icônes des dossiers.
                AppName().padding(.leading, 8 + LayoutPrefs.shared.lightsRoom(76))
                Spacer()
                IconButton(symbol: "sidebar.left", label: L("sidebar.hide"), size: 30, radius: Theme.R.button, fill: nil) { model.toggleSidebar() }
            }
            .padding(.horizontal, 10)
            .frame(height: Theme.M.topRow)
            .background(WindowDragArea())
            if !model.modes.enabled.isEmpty {
                ModeSwitcher().frame(maxWidth: .infinity).padding(.bottom, 10)
            }
            if model.account == nil {
                Text(L("sidebar.empty"))
                    .font(Theme.font(13))
                    .foregroundStyle(Theme.textSubtle)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(24)
            } else {
                JumpField()
                if model.isJumping { JumpResults() } else { folderList }
            }
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { if let tint = ColorPrefs.shared.sidebarTint { tint.wash(level: ColorPrefs.shared.sidebarTintLevel) } }
        .surface(Theme.panel, radius: Theme.R.panel)
        .clipShape(RoundedRectangle(cornerRadius: Theme.R.panel, style: .continuous))
    }

    private var footer: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                if let account = model.account {
                    Text(L("sidebar.footer", account.username, model.folders.count))
                        .font(Theme.font(12))
                        .foregroundStyle(Theme.textMuted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(L("sidebar.footer", account.username, model.folders.count))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(height: 34)
            .rounded(Theme.control, radius: Theme.R.button)
            IconButton(symbol: "slider.horizontal.3", label: L("sidebar.settings"), size: 34, fill: Theme.control, stroked: false) { openSettings() }
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    @State private var dragSection: SidebarSection?
    @State private var dragY: CGFloat = 0
    @State private var sectionFrames: [SidebarSection: CGRect] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var layout: SidebarLayout { SidebarLayout.shared }

    /// Sections montrées, dans l'ordre choisi (Épinglés absente tant que rien n'est épinglé).
    private var shownSections: [SidebarSection] {
        layout.order.filter { $0 != .pinned || !model.pinnedFolders.isEmpty }
    }

    private var folderList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(shownSections) { section in
                        sectionView(section)
                    }
                }
                .padding(.bottom, 6)
                .coordinateSpace(.named("sidebarList"))
                .onPreferenceChange(SectionFramesKey.self) { sectionFrames = $0 }
                .overlay(alignment: .topLeading) { dropSlot }
            }
            .scrollIndicators(.automatic)
            .focusable()
            .focused($listFocused)
            .focusEffectDisabled()
            .onKeyPress(.upArrow) { model.moveSelection(-1); return .handled }
            .onKeyPress(.downArrow) { model.moveSelection(1); return .handled }
            .onKeyPress(.rightArrow) { model.expandOrDescend(); return .handled }
            .onKeyPress(.leftArrow) { model.collapseOrAscend(); return .handled }
            .onChange(of: model.selectedFolderID) { scrollToSelection(proxy) }
            // Après « Aller à un dossier » la liste vient de reparaître : elle défile elle aussi jusqu'au dossier choisi.
            .onAppear { scrollToSelection(proxy) }
        }
    }

    // MARK: Sections

    @ViewBuilder private func sectionView(_ section: SidebarSection) -> some View {
        let lifted = dragSection == section
        VStack(alignment: .leading, spacing: 0) {
            header(section)
            if !layout.isCollapsed(section) {
                VStack(alignment: .leading, spacing: 0) { content(section) }
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .clipped()  // le contenu glisse sous le titre en se repliant
        .padding(.bottom, lifted ? 6 : 0)
        .background {
            if lifted {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card)
                    .shadow(color: .black.opacity(0.35), radius: 14, y: 8)
            }
        }
        .background(GeometryReader { geo in
            Color.clear.preference(key: SectionFramesKey.self, value: [section: geo.frame(in: .named("sidebarList"))])
        })
        .scaleEffect(lifted ? 1.015 : 1)
        .offset(y: lifted ? dragY : shift(of: section))
        .zIndex(lifted ? 1 : 0)
        .animation(reduceMotion || lifted ? nil : .snappy(duration: 0.22), value: dropIndex)
    }

    private func header(_ section: SidebarSection) -> some View {
        SidebarSectionHeader(section: section, title: title(of: section), total: total(of: section),
                             onDrag: { y in
                                 if dragSection == nil { dragSection = section }
                                 dragY = y
                             },
                             onEnd: { drop() }) {
            if section == .folders { TreeHeader() }
        }
    }

    private func title(of section: SidebarSection) -> String {
        switch section {
        case .boxes: model.accounts.count > 1 ? L("sidebar.allAccounts") : L("sidebar.mailboxes")
        case .labels: L("label.section")
        case .filters: L("sidebar.filters")
        case .pinned: L("sidebar.pinned")
        case .folders: L("sidebar.folders")
        }
    }

    /// Non-lus montrés à droite d'une section repliée.
    private func total(of section: SidebarSection) -> Int {
        switch section {
        case .boxes: model.accounts.count > 1 ? model.unifiedUnread(.inbox) : (model.mainFolders.first { $0.role == FolderRole.inbox.rawValue }?.unreadCount ?? 0)
        case .labels: model.labelCounts.values.reduce(0, +)
        case .filters: model.filterStats.ads + model.filterStats.suspects
        case .pinned: model.pinnedFolders.reduce(0) { $0 + $1.unreadCount }
        case .folders: 0
        }
    }

    @ViewBuilder private func content(_ section: SidebarSection) -> some View {
        switch section {
        case .boxes:
            if model.accounts.count > 1 {
                UnifiedRow(role: .inbox)
                UnifiedRow(role: .sent)
                OutboxRow()
                LaterRows()
                ForEach(model.accounts, id: \.secretKey) { account in
                    AccountSection(account: account, select: select)
                }
            } else {
                ForEach(model.mainFolders) { folder in
                    MainFolderRow(folder: folder, select: select).id("m:\(folder.id)")
                }
                OutboxRow()
                LaterRows()
            }
        case .labels:
            LabelRows()
        case .filters:
            FilterRow(verdict: .ad, count: model.filterStats.ads)
            FilterRow(verdict: .suspect, count: model.filterStats.suspects)
        case .pinned:
            ForEach(model.pinnedFolders) { folder in
                PinnedRow(folder: folder, select: select)
            }
        case .folders:
            ForEach(model.treeRows) { row in
                TreeRowView(row: row, select: select).id("t:\(row.id)")
            }
        }
    }

    // MARK: Déplacement d'une section

    /// Rang où tomberait la section déplacée, dans l'ordre des sections montrées.
    private var dropIndex: Int? {
        guard let dragged = dragSection, let frame = sectionFrames[dragged] else { return nil }
        let mid = frame.midY + dragY
        return shownSections.filter { $0 != dragged }.filter { (sectionFrames[$0]?.midY ?? 0) < mid }.count
    }

    /// Les autres sections s'écartent pour laisser la place.
    private func shift(of section: SidebarSection) -> CGFloat {
        guard let dragged = dragSection, let target = dropIndex, let height = sectionFrames[dragged]?.height,
              let from = shownSections.firstIndex(of: dragged), let index = shownSections.firstIndex(of: section) else { return 0 }
        if from < target, index > from, index <= target { return -height }
        if target < from, index >= target, index < from { return height }
        return 0
    }

    /// Emplacement pointillé où la section va se poser.
    @ViewBuilder private var dropSlot: some View {
        if let dragged = dragSection, let target = dropIndex, let frame = sectionFrames[dragged],
           let from = shownSections.firstIndex(of: dragged) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(ColorPrefs.shared.sidebarTint.map { Color(nsColor: $0.pastel) } ?? Theme.accent,
                              style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .opacity(0.7)
                .frame(width: frame.width, height: frame.height)
                .offset(x: frame.minX, y: slotTop(target: target, from: from, height: frame.height, fallback: frame.minY))
                .allowsHitTesting(false)
                .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: target)
        }
    }

    /// Haut de l'emplacement : celui de la section qu'on remplace vers le haut, ou le bas de celle qu'on dépasse vers le bas.
    private func slotTop(target: Int, from: Int, height: CGFloat, fallback: CGFloat) -> CGFloat {
        if target == from { return sectionFrames[shownSections[from]]?.minY ?? fallback }
        if target < from { return sectionFrames[shownSections[target]]?.minY ?? fallback }
        return (sectionFrames[shownSections[target]]?.maxY ?? fallback) - height
    }

    private func drop() {
        guard let dragged = dragSection else { return }
        let target = dropIndex
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
            if let target {
                // Rang dans l'ordre complet (Épinglés cachée comprise) : on se place avant la section qui suit.
                let others = shownSections.filter { $0 != dragged }
                if target < others.count, let at = layout.order.filter({ $0 != dragged }).firstIndex(of: others[target]) {
                    layout.move(dragged, to: at)
                } else {
                    layout.move(dragged, to: layout.order.count)
                }
            }
            dragSection = nil
            dragY = 0
        }
    }

    private func scrollToSelection(_ proxy: ScrollViewProxy) {
        guard let folder = model.selectedFolder else { return }
        let target = folder.role == nil ? "t:\(folder.path)" : "m:\(folder.id)"
        // Laisse l'arbre se déplier avant de défiler jusqu'au dossier.
        Task { @MainActor in proxy.scrollTo(target) }
    }

    /// Un clic donne aussi le clavier à la liste : les flèches naviguent ensuite entre les dossiers.
    private func select(_ id: Int64) {
        model.selectFolder(id)
        listFocused = true
    }
}

/// Réception ou Envoyés de tous les comptes.
private struct UnifiedRow: View {
    @Environment(AppModel.self) private var model
    let role: FolderRole

    var body: some View {
        let selected = model.unified == role && !model.compose.outboxShown
        let unread = role == .inbox ? model.unifiedUnread(role) : 0
        Button { model.selectUnified(role) } label: {
            HStack(spacing: 10) {
                Tile(symbol: role == .inbox ? "tray.2" : "paperplane", color: role == .inbox ? Theme.blue : Theme.green)
                Text(L("folder.\(role.rawValue)")).font(Theme.font(13, selected ? .semibold : .regular)).foregroundStyle(Theme.textStrong)
                Spacer(minLength: 0)
                if unread > 0 { Text("\(unread)").font(Theme.font(12)).foregroundStyle(Theme.textMuted) }
            }
            .padding(.horizontal, 10)
            .frame(height: IconPrefs.shared.size.row)
            .rounded(selected ? ColorPrefs.shared.sidebarSelected : .clear, radius: Theme.R.row)
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(MessageDrop(role: role.rawValue))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Un compte : son nom (repliable) puis ses dossiers principaux.
private struct AccountSection: View {
    @Environment(AppModel.self) private var model
    let account: AccountConfig
    let select: (Int64) -> Void
    @AppStorage("collapsedAccounts") private var collapsed = ""

    private var isCollapsed: Bool { collapsed.split(separator: "\n").contains(Substring(account.secretKey)) }

    var body: some View {
        Button {
            var keys = collapsed.split(separator: "\n").map(String.init)
            if let index = keys.firstIndex(of: account.secretKey) { keys.remove(at: index) } else { keys.append(account.secretKey) }
            collapsed = keys.joined(separator: "\n")
            if !isCollapsed { model.selectAccount(account) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down").font(Theme.font(9, .bold))
                Circle().fill(model.color(of: account)).frame(width: 7, height: 7)
                Text(account.label).lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(Theme.font(11, .semibold))
            .foregroundStyle(Theme.textMuted)
            .padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
        .help(account.emailAddress)
        if !isCollapsed {
            ForEach(model.mainFolders(of: account)) { folder in
                MainFolderRow(folder: folder, select: select).id("m:\(folder.id)")
            }
        }
    }
}

private struct OutboxRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button { model.compose.outboxShown = true } label: {
            HStack(spacing: 10) {
                Tile(symbol: "clock.fill", color: Theme.palette[0])
                Text(L("outbox.title")).font(Theme.font(13, model.compose.outboxShown ? .semibold : .regular)).foregroundStyle(Theme.textStrong)
                Spacer(minLength: 0)
                if !model.compose.outbox.isEmpty {
                    Text("\(model.compose.outbox.count)").font(Theme.font(12)).foregroundStyle(Theme.textMuted)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: IconPrefs.shared.size.row)
            .rounded(model.compose.outboxShown ? ColorPrefs.shared.sidebarSelected : .clear, radius: Theme.R.row)
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(model.compose.outboxShown ? .isSelected : [])
    }
}

/// « Reportés » et « À relancer ».
private struct LaterRows: View {
    var body: some View {
        BoxRow(box: .snoozed)
        BoxRow(box: .followUp)
        AttachmentsRow()
    }
}

private struct AttachmentsRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let selected = model.attachmentsShown && !model.compose.outboxShown
        Button { model.openAttachments() } label: {
            HStack(spacing: 10) {
                Tile(symbol: "paperclip", color: Theme.indigo)
                Text(L("att.box")).font(Theme.font(13, selected ? .semibold : .regular)).foregroundStyle(Theme.textStrong)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(height: IconPrefs.shared.size.row)
            .rounded(selected ? ColorPrefs.shared.sidebarSelected : .clear, radius: Theme.R.row)
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct BoxRow: View {
    @Environment(AppModel.self) private var model
    let box: MessageQuery.Box

    var body: some View {
        let selected = model.box == box && !model.compose.outboxShown
        let count = box == .snoozed ? model.snoozedCount : model.followUpCount
        Button { model.selectBox(box) } label: {
            HStack(spacing: 10) {
                Tile(symbol: box.symbol, color: box.color)
                Text(box.title).font(Theme.font(13, selected ? .semibold : .regular)).foregroundStyle(Theme.textStrong)
                Spacer(minLength: 0)
                if count > 0 { Text(count.formatted()).font(Theme.font(12)).foregroundStyle(Theme.textMuted) }
            }
            .padding(.horizontal, 10)
            .frame(height: IconPrefs.shared.size.row)
            .rounded(selected ? ColorPrefs.shared.sidebarSelected : .clear, radius: Theme.R.row)
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension MessageQuery.Box {
    var title: String {
        switch self {
        case .snoozed: L("box.snoozed")
        case .followUp: L("box.followUp")
        case .labeled(let label): label.map(LabelNames.name) ?? L("label.section")
        }
    }
    var symbol: String { self == .snoozed ? "moon.zzz" : "bell" }
    var color: Color { self == .snoozed ? Theme.indigo : Theme.orange }
}

private enum Layout {
    static let chevron: CGFloat = 10
    static let indent: CGFloat = 14
}

// MARK: Aller à un dossier

private struct JumpField: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.textMuted).accessibilityHidden(true)
            TextField(L("sidebar.jump"), text: $model.jumpText)
                .focused($focused)
                .onChange(of: model.focusJumpTick) { focused = true }
                // Un résultat choisi à la souris vide le champ : il rend alors le clavier.
                .onChange(of: model.isJumping) { _, jumping in if !jumping { focused = false } }
                .onKeyPress(.downArrow) { model.moveJumpSelection(1); return .handled }
                .onKeyPress(.upArrow) { model.moveJumpSelection(-1); return .handled }
                .onKeyPress(.escape) {
                    model.jumpText = ""
                    focused = false
                    return .handled
                }
                .onSubmit {
                    model.openJumpSelection()
                    focused = false
                }
        }
        .modifier(CapsuleField(height: 32, focused: focused))
        .help(L("sidebar.jump.help"))
        .padding(.horizontal, 10)
        .padding(.bottom, 4)
    }
}

private struct JumpResults: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let results = model.jumpResults
        if results.isEmpty {
            Text(L("sidebar.noResults"))
                .font(Theme.font(13))
                .foregroundStyle(Theme.textSubtle)
                .padding(.horizontal, 20)
                .padding(.top, 8)
            Spacer(minLength: 0)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(results.enumerated()), id: \.element.id) { index, folder in
                            JumpResultRow(folder: folder, highlighted: index == model.jumpIndex).id(folder.id)
                        }
                    }
                }
                .onChange(of: model.jumpIndex) {
                    if results.indices.contains(model.jumpIndex) { proxy.scrollTo(results[model.jumpIndex].id) }
                }
            }
        }
    }
}

private struct JumpResultRow: View {
    @Environment(AppModel.self) private var model
    let folder: FolderSummary
    let highlighted: Bool

    var body: some View {
        Button { model.selectFolder(folder.id) } label: {
            RowBody(
                folder: folder, title: model.displayName(for: folder), subtitle: parentPath(folder), strong: highlighted || folder.unreadCount > 0,
                count: folder.unreadCount)
        }
        .buttonStyle(.plain)
        .modifier(RowChrome(selected: highlighted, hovering: false, height: Theme.M.doubleRow))
        .modifier(MessageDrop(folder: folder))
        .help(folder.displayPath)
    }
}

/// « ADMINISTRATIONS › BANQUE » : où se trouve le dossier (rien pour un dossier de premier niveau ou principal).
private func parentPath(_ folder: FolderSummary) -> String? {
    guard folder.role == nil else { return nil }
    let names = FolderTree.breadcrumb(for: folder).dropLast().map(\.name)
    return names.isEmpty ? nil : names.joined(separator: " › ")
}

// MARK: Rangées

private struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(Theme.font(11, .semibold))
            .foregroundStyle(Theme.textMuted)
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 5)
    }
}

private struct TreeHeader: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 4) {
            iconButton("folder.badge.plus", help: L("folder.new")) { model.askNewFolder() }
            iconButton("arrow.up.to.line", help: L("sidebar.collapseAll")) { model.collapseAll() }
            iconButton(model.hideEmptyFolders ? "eye.slash" : "eye", help: model.hideEmptyFolders ? L("sidebar.showEmpty") : L("sidebar.hideEmpty")) {
                model.hideEmptyFolders.toggle()
            }
        }
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(Theme.font(12)).foregroundStyle(Theme.textMuted).frame(width: 20, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Contenu commun d'une rangée : tuile, nom (et sous-ligne), compteur.
private struct RowBody: View {
    let folder: FolderSummary?
    var rootPath: String = ""
    var symbol: String?
    let title: String
    var subtitle: String?
    let strong: Bool
    var count = 0
    var asPill = false

    var body: some View {
        HStack(spacing: 10) {
            Tile(symbol: symbol ?? FolderLook.symbol(folder), color: folder.map(FolderLook.color) ?? FolderLook.color(rootPath: rootPath))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(Theme.font(13, strong ? .semibold : .regular)).foregroundStyle(strong ? Theme.textStrong : Theme.text).lineLimit(1)
                if let subtitle {
                    Text(subtitle).font(Theme.font(11)).foregroundStyle(Theme.textMuted).lineLimit(1).truncationMode(.head)
                }
            }
            Spacer(minLength: 8)
            if count > 0 {
                if asPill {
                    let look = ColorPrefs.shared.style(.sidebar).tile(Theme.blue)
                    Text(count.formatted()).font(Theme.font(11, .bold)).foregroundStyle(look.ink)
                        .padding(.horizontal, 7).frame(minWidth: 22).frame(height: 20)
                        .rounded(look.fill, radius: Theme.R.button)
                } else {
                    Text(count.formatted()).font(Theme.font(12)).foregroundStyle(Theme.textMuted)
                }
            }
        }
        .frame(maxHeight: .infinity)  // toute la hauteur de la rangée se clique
        .contentShape(Rectangle())
    }
}

/// Épingle ou retire des épinglés, au bout d'une ligne.
private struct PinButton: View {
    @Environment(AppModel.self) private var model
    let folder: FolderSummary

    var body: some View {
        let label = folder.pinned ? L("sidebar.unpin") : L("sidebar.pin")
        Button { model.togglePin(folder) } label: {
            Image(systemName: folder.pinned ? "pin.slash" : "pin")
                .font(Theme.font(12))
                .foregroundStyle(Theme.textMuted)
                .frame(width: 20, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Forme commune : marges de 10, rangée arrondie, fond au survol et à la sélection.
private struct RowChrome: ViewModifier {
    let selected: Bool
    let hovering: Bool
    var height: CGFloat?

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 10)
            .frame(height: height ?? IconPrefs.shared.size.row)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .rounded(selected ? ColorPrefs.shared.sidebarSelected : (hovering ? ColorPrefs.shared.sidebarSelected.opacity(0.55) : .clear), radius: Theme.R.row)
            .padding(.horizontal, 10)
    }
}

/// Un dossier de la barre accepte les messages glissés depuis la liste ; il s'entoure de la couleur d'accent quand on le survole.
private struct MessageDrop: ViewModifier {
    @Environment(AppModel.self) private var model
    var folder: FolderSummary?
    /// Boîte commune : le dossier de ce rôle dans le compte de chaque message.
    var role: String?
    /// Dossier replié de l'arbre : il s'ouvre si l'on s'y attarde en glissant, comme dans le Finder.
    var expand: (() -> Void)?

    /// Le survol est retenu par le modèle et non par la ligne : il survit aux rafraîchissements de la barre pendant le glisser.
    private var key: String { folder.map { "f:\($0.id)" } ?? role.map { "r:\($0)" } ?? "" }
    private var targeted: Bool { !key.isEmpty && model.dropTarget == key }

    private var accepts: Bool {
        if let folder { return model.canDrop(on: folder) }
        if let role { return model.canDrop(onRole: role) }
        return false
    }

    func body(content: Content) -> some View {
        content
            .overlay {
                if targeted, accepts {
                    RoundedRectangle(cornerRadius: Theme.R.row, style: .continuous)
                        .strokeBorder(Theme.accent, lineWidth: 2)
                        .padding(.horizontal, 10)
                        .allowsHitTesting(false)
                }
            }
            .onDrop(of: [.plainText], delegate: Delegate(model: model, key: key, folder: folder, role: role))
            .task(id: targeted) {
                guard targeted, let expand, !model.draggedMessages.isEmpty else { return }
                try? await Task.sleep(for: .milliseconds(700))
                if targeted, !Task.isCancelled { expand() }
            }
    }

    @MainActor
    struct Delegate: DropDelegate {
        let model: AppModel
        let key: String
        let folder: FolderSummary?
        let role: String?

        func dropEntered(info: DropInfo) { model.dropTarget = key }
        // Rappelé à chaque mouvement : le contour revient même si la ligne a été redessinée entre-temps.
        func dropUpdated(info: DropInfo) -> DropProposal? {
            if model.dropTarget != key { model.dropTarget = key }
            return DropProposal(operation: .move)
        }
        func dropExited(info: DropInfo) { if model.dropTarget == key { model.dropTarget = nil } }
        func performDrop(info: DropInfo) -> Bool {
            model.dropTarget = nil
            if let folder { return model.dropDragged(on: folder) }
            if let role { return model.dropDragged(onRole: role) }
            return false
        }
    }
}

private struct MainFolderRow: View {
    @Environment(AppModel.self) private var model
    let folder: FolderSummary
    let select: (Int64) -> Void
    @State private var hovering = false

    private var selected: Bool { folder.id == model.selectedFolderID && model.smartFilter == nil }
    private var name: String { model.displayName(for: folder) }

    var body: some View {
        Button { select(folder.id) } label: {
            RowBody(folder: folder, title: name, strong: selected, count: folder.unreadCount, asPill: folder.role == "inbox")
                .modifier(RowChrome(selected: selected, hovering: hovering))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .modifier(MessageDrop(folder: folder))
        .accessibilityLabel(folder.unreadCount > 0 ? L("sidebar.unread", name, folder.unreadCount) : name)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            if let role = folder.role, role == "trash" || role == "junk" {
                Button(L("delete.empty.menu.\(role)")) { model.askEmpty(folder) }.disabled(folder.messageCount == 0)
            }
        }
    }
}

/// « Publicités » et « Suspects » : la Réception vue à travers le filtrage.
private struct FilterRow: View {
    @Environment(AppModel.self) private var model
    let verdict: Verdict
    let count: Int
    @State private var hovering = false

    private var selected: Bool { model.smartFilter == verdict }

    var body: some View {
        Button { model.selectFilter(verdict) } label: {
            HStack(spacing: 10) {
                Tile(symbol: verdict.symbol, color: verdict.color)
                Text(verdict.title).font(Theme.font(13, selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Theme.textStrong : Theme.text).lineLimit(1)
                Spacer(minLength: 8)
                if count > 0 { Text(count.formatted()).font(Theme.font(12)).foregroundStyle(Theme.textMuted) }
            }
            .frame(maxHeight: .infinity)
            .modifier(RowChrome(selected: selected, hovering: hovering))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Dossier épinglé : son nom, et sous le nom où il se trouve (deux « MAIF » ne se confondent pas).
private struct PinnedRow: View {
    @Environment(AppModel.self) private var model
    let folder: FolderSummary
    let select: (Int64) -> Void
    @State private var hovering = false

    private var selected: Bool { folder.id == model.selectedFolderID }
    private var showPin: Bool { hovering || selected }

    var body: some View {
        HStack(spacing: 6) {
            Button { select(folder.id) } label: {
                RowBody(
                    folder: folder, symbol: "pin", title: model.displayName(for: folder), subtitle: parentPath(folder),
                    strong: selected, count: showPin ? 0 : folder.unreadCount)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(folder.unreadCount > 0 ? L("sidebar.unread", folder.displayPath, folder.unreadCount) : folder.displayPath)
            if showPin { PinButton(folder: folder) }
        }
        .modifier(RowChrome(selected: selected, hovering: hovering, height: Theme.M.doubleRow))
        .onHover { hovering = $0 }
        .modifier(MessageDrop(folder: folder))
        .help(folder.displayPath)
    }
}

/// Une ligne de l'arbre : retrait par niveau, flèche pour déplier, nom sur une seule ligne, non lus, épingle au survol.
private struct TreeRowView: View {
    @Environment(AppModel.self) private var model
    let row: FolderRow
    let select: (Int64) -> Void
    @State private var hovering = false

    private var selected: Bool { row.folder != nil && row.folder?.id == model.selectedFolderID }
    /// L'épingle prend la place du nombre de non lus, au survol et sur le dossier ouvert.
    private var showPin: Bool { row.folder != nil && (hovering || selected) }
    private var fullPath: String { row.folder?.displayPath ?? MailboxText.decode(row.id) }

    var body: some View {
        HStack(spacing: 10) {
            chevron
            Button { if let folder = row.folder { select(folder.id) } else { model.toggleExpanded(row.id) } } label: {
                RowBody(folder: row.folder, rootPath: row.id, symbol: "folder", title: row.name, strong: selected, count: showPin ? 0 : row.unread)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(row.unread > 0 ? L("sidebar.unread", row.name, row.unread) : row.name)
            .accessibilityAddTraits(selected ? .isSelected : [])
            if showPin, let folder = row.folder { PinButton(folder: folder) }
        }
        .padding(.leading, CGFloat(row.depth) * Layout.indent)
        .modifier(RowChrome(selected: selected, hovering: hovering))
        .onHover { hovering = $0 }
        .modifier(MessageDrop(folder: row.folder, expand: row.hasChildren && !row.isExpanded ? { model.toggleExpanded(row.id) } : nil))
        .help(fullPath)
        .contextMenu {
            Button(L("folder.new")) { model.askNewFolder(inside: row.folder?.path ?? row.id, delimiter: row.folder?.delimiter) }
            if let folder = row.folder, model.canRenameFolder(folder) {
                Button(L("folder.rename")) { model.askRename(folder) }
            }
            Divider()
            if let folder = row.folder {
                Button(folder.pinned ? L("sidebar.unpin") : L("sidebar.pin")) { model.togglePin(folder) }
                if model.canDeleteFolder(folder, hasChildren: row.hasChildren) {
                    Button(L("folder.delete")) { model.pendingFolderDelete = folder }
                }
                Divider()
            }
            Button(L("sidebar.collapseAll")) { model.collapseAll() }
        }
    }

    @ViewBuilder private var chevron: some View {
        if row.hasChildren {
            Button { model.toggleExpanded(row.id) } label: {
                Image(systemName: "chevron.right")
                    .font(Theme.font(10, .semibold))
                    .rotationEffect(.degrees(row.isExpanded ? 90 : 0))
                    .foregroundStyle(Theme.textMuted)
                    .frame(width: Layout.chevron, height: IconPrefs.shared.size.row)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(row.isExpanded ? L("sidebar.collapse") : L("sidebar.expand"))
        } else {
            Color.clear.frame(width: Layout.chevron, height: 1)
        }
    }
}
