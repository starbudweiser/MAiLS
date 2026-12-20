import AppKit
import MAiLSCore
import SwiftUI

/// Colonne de gauche de la carte : la liste des messages (ou « aucun message »).
struct MessageColumn: View {
    @Environment(AppModel.self) private var model
    /// Lignes larges sur une seule ligne (disposition verticale).
    var wide = false

    var body: some View {
        ZStack {
            MessageListView(model: model, query: model.query, revision: model.listRevision, role: currentRole,
                            colors: "\(ColorPrefs.shared.signature)-\(IconPrefs.shared.size)-\(wide)", wide: wide)
                .padding(6)
            if model.listCount == 0, model.query != nil {
                Text(model.query?.search == nil ? L("list.empty") : L("list.noResults"))
                    .font(Theme.font(13))
                    .foregroundStyle(Theme.textSubtle)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var currentRole: String? { model.unified?.rawValue ?? model.selectedFolder?.role }
}

/// `NSTableView` paginée : 120 Hz sur des dizaines de milliers de messages. Seules les pages visibles (200 lignes) sont chargées.
struct MessageListView: NSViewRepresentable {
    let model: AppModel
    let query: MessageQuery?
    let revision: Int
    let role: String?
    /// Change quand les couleurs changent : les cellules se redessinent.
    let colors: String
    var wide = false

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> NSScrollView {
        let table = ListTableView()
        table.model = model
        let menu = NSMenu()
        menu.delegate = context.coordinator
        table.menu = menu
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("message"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = MessageCellView.height(wide: wide)
        context.coordinator.wide = wide
        table.intercellSpacing = NSSize(width: 0, height: 2)
        table.style = .plain
        table.backgroundColor = .clear
        table.allowsEmptySelection = true
        table.allowsMultipleSelection = true
        // Glisser des messages vers un dossier de la barre latérale ; hors de MAiLS, on n'emporte que leur sujet.
        table.setDraggingSourceOperationMask(.move, forLocal: true)
        table.setDraggingSourceOperationMask(.copy, forLocal: false)
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        // Un clic sur la ligne déjà choisie rouvre le message s'il n'est plus affiché (la sélection ne change pas).
        table.target = context.coordinator
        table.action = #selector(Coordinator.rowClicked)
        table.setAccessibilityLabel(L("folder.inbox"))
        context.coordinator.table = table

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.sync(query: query, revision: revision, role: role)
        context.coordinator.wide = wide
        if context.coordinator.colors != colors {
            context.coordinator.colors = colors
            guard let table = context.coordinator.table else { return }
            // Nouvelle couleur ou taille : la ligne choisie le reste, sans rouvrir le message.
            let selected = table.selectedRowIndexes
            context.coordinator.suppressSelection = true
            table.rowHeight = MessageCellView.height(wide: wide)
            table.reloadData()
            table.selectRowIndexes(selected, byExtendingSelection: false)
            table.enumerateAvailableRowViews { row, _ in row.needsDisplay = true }
            context.coordinator.suppressSelection = false
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
        static let pageSize = 200
        let model: AppModel
        weak var table: NSTableView?
        var colors = ""
        var wide = false
        private var query: MessageQuery?
        private var revision = -1
        private var role: String?
        private var rowCount = 0
        private var pages: [Int: [MessageSummary]] = [:]
        private var inFlight: Set<Int> = []
        private var generation = 0
        var suppressSelection = false

        init(model: AppModel) { self.model = model }

        func sync(query: MessageQuery?, revision: Int, role: String?) {
            guard query != self.query || revision != self.revision || role != self.role else { return }
            let sameList = query == self.query
            self.query = query
            self.revision = revision
            self.role = role
            reload(keepSelection: sameList)
        }

        private func reload(keepSelection: Bool) {
            generation += 1
            let gen = generation
            guard let query else {
                rowCount = 0
                pages = [:]
                table?.reloadData()
                model.setListCount(0)
                return
            }
            let store = model.store
            Task { [weak self] in
                let count = (try? await store.count(query)) ?? 0
                guard let self, gen == self.generation, let table = self.table else { return }
                let oldCount = self.rowCount
                // Les rangs ont pu changer : une sélection multiple est abandonnée plutôt que déplacée sur d'autres messages.
                let many = table.selectedRowIndexes.count > 1
                if many { self.model.clearSelection() }
                let selected = many ? -1 : table.selectedRow
                self.rowCount = count
                self.pages = [:]
                self.inFlight = []
                self.suppressSelection = true
                if many { table.deselectAll(nil) }
                table.reloadData()
                var advance = self.model.takeAdvanceSelection()
                // Un autre rechargement a pu consommer l'ordre « passer au suivant » : si le message choisi a quitté la liste
                // (plus aucun message ouvert, moins de lignes), le suivant s'ouvre quand même, jamais le voisin du dessus en silence.
                let cleared = self.model.selectedUID == nil && self.model.selectedMessage == nil
                if !advance, keepSelection, cleared, selected >= 0, count < oldCount { advance = true }
                if advance, selected >= 0, count > 0 {
                    table.deselectAll(nil)  // sinon la même ligne reste « choisie » et le nouveau message ne s'ouvre pas
                    self.suppressSelection = false
                    self.model.setListCount(count)
                    await self.select(row: min(selected, count - 1))
                    return
                }
                if keepSelection, selected >= 0 {
                    // Les nouveaux messages arrivent en haut : la ligne choisie descend d'autant.
                    let moved = selected + (count - oldCount)
                    if moved >= 0, moved < count {
                        table.selectRowIndexes(IndexSet(integer: moved), byExtendingSelection: false)
                        // La ligne en surbrillance doit être celle qui est ouverte.
                        self.suppressSelection = false
                        await self.syncOpened(row: moved)
                        self.suppressSelection = true
                    }
                } else if !keepSelection {
                    table.deselectAll(nil)
                    table.scrollRowToVisible(0)
                    // Les premiers messages d'un dossier qu'on ouvre sont téléchargés d'avance.
                    self.model.prefetch((0..<6).compactMap { self.summary(at: $0) })
                }
                self.suppressSelection = false
                self.model.setListCount(count)
            }
        }

        /// Ouvre la ligne en surbrillance si le lecteur montre autre chose (sélection déplacée sans notification).
        private func syncOpened(row: Int) async {
            guard let query else { return }
            let gen = generation
            let page = row / Self.pageSize
            if pages[page] == nil {
                let rows = (try? await model.store.page(query, offset: page * Self.pageSize, limit: Self.pageSize)) ?? []
                guard gen == generation else { return }
                pages[page] = rows
            }
            guard let table, table.selectedRow == row, let one = summary(at: row) else { return }
            if model.selectedUID != one.uid || model.selectedMessage?.folderID != one.folderID || model.reader.isNone { model.open(one) }
        }

        /// Choisit une ligne dont la page n'est peut-être pas encore chargée : le message s'ouvre.
        private func select(row: Int) async {
            guard let query else { return }
            let page = row / Self.pageSize
            let gen = generation
            let rows = (try? await model.store.page(query, offset: page * Self.pageSize, limit: Self.pageSize)) ?? []
            guard gen == generation, let table else { return }
            pages[page] = rows
            table.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: 0))
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            table.scrollRowToVisible(row)
            if table.selectedRow == row, let one = summary(at: row), model.selectedUID != one.uid || model.reader.isNone { model.open(one) }
        }

        // MARK: Menu contextuel

        private var trashTitle: String { model.canDeleteForever ? L("delete.menu") : L("action.trash") }

        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            guard let table, table.clickedRow >= 0 else { return }
            if table.selectedRowIndexes.count > 1, table.selectedRowIndexes.contains(table.clickedRow) {
                for (title, action, shown) in [
                    (L("action.archive"), #selector(archive), model.canMove(toRole: "archive")),
                    (trashTitle, #selector(trash), model.canMove(toRole: "trash")),
                    (L("action.junk"), #selector(junk), model.canMove(toRole: "junk")),
                    (L("action.inbox"), #selector(restore), model.canMove(toRole: "inbox")),
                    (model.selectedIsRead ? L("action.markUnread") : L("action.markRead"), #selector(toggleRead), model.hasBulk),
                ] where shown {
                    let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
                    entry.target = self
                    menu.addItem(entry)
                }
                if !model.showSignatures {
                    if !menu.items.isEmpty { menu.addItem(.separator()) }
                    addLabels(menu)
                }
                if model.agent.canShare {
                    menu.addItem(.separator())
                    let all = model.bulk.allSatisfy(model.agent.isShared)
                    let entry = NSMenuItem(title: all ? L("agent.unshare") : L("agent.share"), action: #selector(toggleShare), keyEquivalent: "")
                    entry.target = self
                    menu.addItem(entry)
                }
                return
            }
            // Le menu agit sur la ligne cliquée : elle devient la ligne choisie.
            table.selectRowIndexes(IndexSet(integer: table.clickedRow), byExtendingSelection: false)
            guard model.selectedMessage != nil else { return }
            func item(_ title: String, _ action: Selector) {
                let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
                entry.target = self
                menu.addItem(entry)
            }
            addLater(menu)
            addMoveTo(menu)
            if model.canMove(toRole: "archive") { item(L("action.archive"), #selector(archive)) }
            if model.canMove(toRole: "trash") { item(trashTitle, #selector(trash)) }
            if model.canMove(toRole: "inbox") { item(L("action.inbox"), #selector(restore)) }
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            item(model.selectedIsRead ? L("action.markUnread") : L("action.markRead"), #selector(toggleRead))
            item(L("pdf.menu"), #selector(exportPDF))
            menu.addItem(.separator())
            if model.canUnsubscribe { item(L("filter.unsubscribe"), #selector(unsubscribe)) }
            if model.senderToBlock != nil { item(L("filter.block.menu"), #selector(block)) }
            if model.selectedIsSuspect { item(L("filter.alert.legit"), #selector(markSafe)) }
            item(model.selectedIsAd ? L("filter.notAd") : L("filter.isAd"), #selector(toggleAd))
            if model.agent.canShare, let one = model.selectedMessage {
                menu.addItem(.separator())
                item(model.agent.isShared(one) ? L("agent.unshare") : L("agent.share"), #selector(toggleShare))
            }
        }

        private func submenu(_ title: String, _ entries: [NSMenuItem], in menu: NSMenu) {
            let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let child = NSMenu()
            entries.forEach { $0.target = self; child.addItem($0) }
            parent.submenu = child
            menu.addItem(parent)
        }

        /// Étiquettes et échéances : pour le message choisi comme pour une sélection multiple.
        private func addLabels(_ menu: NSMenu) {
            let current = model.selectedLabel
            var labels = FlagLabel.allCases.map { label in
                let entry = NSMenuItem(title: LabelNames.name(label), action: #selector(setLabel(_:)), keyEquivalent: "")
                entry.tag = label.rawValue
                entry.state = current == label ? .on : .off
                entry.image = NSImage(systemSymbolName: "flag.fill", accessibilityDescription: nil)?
                    .withSymbolConfiguration(.init(paletteColors: [NSColor(ColorPrefs.shared.style(.list).tile(LabelLook.color(label)).ink)]))
                return entry
            }
            labels.append(.separator())
            labels += MailStore.dueChoices(now: Date(), calendar: .current).map { choice in
                let entry = NSMenuItem(title: L("label.due") + " : " + L("label.due.\(choice.key)"), action: #selector(setDue(_:)), keyEquivalent: "")
                entry.representedObject = choice.date
                return entry
            }
            if current != nil || model.hasBulk {
                labels.append(.separator())
                labels.append(NSMenuItem(title: L("label.done"), action: #selector(labelDone), keyEquivalent: ""))
                labels.append(NSMenuItem(title: L("label.remove"), action: #selector(removeLabel), keyEquivalent: ""))
            }
            submenu(L("label.menu"), labels, in: menu)
        }

        private func addLater(_ menu: NSMenu) {
            func submenu(_ title: String, _ entries: [NSMenuItem]) { self.submenu(title, entries, in: menu) }
            addLabels(menu)
            let custom = NSMenuItem(title: L("outbox.preset.custom"), action: #selector(pickSnooze), keyEquivalent: "")
            submenu(L("later.snooze"), model.snoozeChoices.map { choice in
                let entry = NSMenuItem(title: L("outbox.preset.\(choice.preset)"), action: #selector(snooze(_:)), keyEquivalent: "")
                entry.representedObject = choice.date
                return entry
            } + [custom])
            submenu(L("later.remind"), [2, 7].map { days in
                let entry = NSMenuItem(title: L("later.followUp.in", days), action: #selector(followUp(_:)), keyEquivalent: "")
                entry.tag = days
                return entry
            })
            if model.selectedIsSnoozed {
                let entry = menu.addItem(withTitle: L("later.unsnooze"), action: #selector(unsnooze), keyEquivalent: "")
                entry.target = self
            }
            if model.selectedNeedsFollowUp {
                let entry = menu.addItem(withTitle: L("later.followUp.done"), action: #selector(followUpDone), keyEquivalent: "")
                entry.target = self
            }
            menu.addItem(.separator())
        }

        @objc private func snooze(_ sender: NSMenuItem) {
            if let date = sender.representedObject as? Date { model.snoozeSelected(until: date) }
        }
        @objc private func pickSnooze() { model.pickingSnooze = true }
        @objc private func setLabel(_ sender: NSMenuItem) {
            let label = FlagLabel(rawValue: sender.tag)
            model.labelSelected(model.selectedLabel == label ? nil : label)
        }
        @objc private func setDue(_ sender: NSMenuItem) { if let date = sender.representedObject as? Date { model.setDueSelected(date) } }
        @objc private func labelDone() { model.doneSelected() }
        @objc private func removeLabel() { model.labelSelected(nil) }
        @objc private func followUp(_ sender: NSMenuItem) { model.followUpSelected(days: sender.tag) }
        @objc private func unsnooze() { model.unsnoozeSelected() }
        @objc private func followUpDone() { model.cancelFollowUpSelected() }

        /// Les dossiers proposés d'après le classement de l'utilisateur, puis « Autre dossier… ».
        private func addMoveTo(_ menu: NSMenu) {
            let found = model.suggestions()
            if !found.isEmpty {
                menu.addItem(.sectionHeader(title: L("sort.menu.header")))
                for one in found {
                    let entry = NSMenuItem(title: model.shortName(one.folder), action: #selector(moveSuggested(_:)), keyEquivalent: "")
                    entry.target = self
                    entry.representedObject = one.folder.id
                    entry.subtitle = Self.reason(one.suggestion.reason)
                    entry.badge = NSMenuItemBadge(string: "\(Int((one.suggestion.confidence * 100).rounded())) %")
                    menu.addItem(entry)
                }
            }
            let other = NSMenuItem(title: L(found.isEmpty ? "sort.menu.move" : "sort.menu.other"), action: #selector(pickFolder), keyEquivalent: "m")
            other.keyEquivalentModifierMask = [.command, .shift]
            other.target = self
            menu.addItem(other)
            menu.addItem(.separator())
        }

        private static func reason(_ reason: SortSuggestion.Reason) -> String {
            switch reason {
            case .sender(let n): L("sort.reason.sender", n)
            case .list: L("sort.reason.list")
            case .domain(let domain): L("sort.reason.domain", domain)
            case .word(let word): L("sort.reason.word", word)
            }
        }

        @objc private func moveSuggested(_ sender: NSMenuItem) {
            if let id = sender.representedObject as? Int64, let folder = model.destinations.first(where: { $0.id == id }) { model.move(to: folder) }
        }
        @objc private func exportPDF() { model.exporting = true }
        @objc private func pickFolder() { model.sorting.picking = true }

        @objc private func archive() { model.move(toRole: "archive") }
        @objc private func trash() { model.move(toRole: "trash") }
        @objc private func restore() { model.move(toRole: "inbox") }
        @objc private func junk() { model.move(toRole: "junk") }
        @objc private func toggleRead() { model.toggleRead() }
        @objc private func unsubscribe() { model.unsubscribe() }
        @objc private func block() { model.requestBlock() }
        @objc private func toggleAd() { model.toggleAd() }
        @objc private func toggleShare() {
            let targets = model.hasBulk ? model.bulk : model.selectedMessage.map { [$0] } ?? []
            if targets.allSatisfy(model.agent.isShared) { model.agent.unshare(targets) } else { model.agent.share(targets) }
        }
        @objc private func markSafe() { model.judge(.normal) }

        private func summary(at row: Int) -> MessageSummary? {
            pages[row / Self.pageSize]?[safe: row % Self.pageSize]
        }

        private func ensurePage(_ page: Int) {
            guard page >= 0, page * Self.pageSize < rowCount, pages[page] == nil, !inFlight.contains(page), let query else { return }
            inFlight.insert(page)
            let gen = generation
            let store = model.store
            Task { [weak self] in
                let rows = (try? await store.page(query, offset: page * Self.pageSize, limit: Self.pageSize)) ?? []
                guard let self, gen == self.generation, let table = self.table else { return }
                self.pages[page] = rows
                self.inFlight.remove(page)
                // Mémoire bornée : les pages loin de la zone lue (et de la ligne choisie) sont relâchées, relues au retour.
                let keep = Set([page, max(0, table.selectedRow) / Self.pageSize])
                for far in self.pages.keys where far != page && !keep.contains(far) && abs(far - page) > 4 { self.pages[far] = nil }
                let range = (page * Self.pageSize)..<min(self.rowCount, (page + 1) * Self.pageSize)
                table.reloadData(forRowIndexes: IndexSet(integersIn: range), columnIndexes: IndexSet(integer: 0))
            }
        }

        /// Les lignes choisies sont lues dans la base : ⌘A couvre aussi celles qui n'ont pas encore été affichées.
        private func selectMany(_ rows: IndexSet) {
            guard let query, let first = rows.first, let last = rows.last else { return }
            let gen = generation
            let store = model.store
            model.selectMany([])  // rien n'agit tant que la sélection n'est pas connue
            Task { [weak self] in
                let found = (try? await store.page(query, offset: first, limit: last - first + 1)) ?? []
                guard let self, gen == self.generation, self.table?.selectedRowIndexes == rows else { return }
                self.model.selectMany(rows.compactMap { found[safe: $0 - first] })
            }
        }

        // MARK: Source de données

        func numberOfRows(in tableView: NSTableView) -> Int { rowCount }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            let id = NSUserInterfaceItemIdentifier("cell")
            let cell = (tableView.makeView(withIdentifier: id, owner: nil) as? MessageCellView) ?? MessageCellView()
            cell.identifier = id
            cell.wide = wide
            let page = row / Self.pageSize
            ensurePage(page)
            if row % Self.pageSize > Self.pageSize - 40 { ensurePage(page + 1) }
            if row % Self.pageSize < 40 { ensurePage(page - 1) }
            if let s = summary(at: row) {
                cell.configure(s, showRecipient: role == "sent" || role == "drafts")
                let owner = query?.folderIDs == nil ? nil : s.folderID.flatMap { model.accountID(ofFolder: $0) }
                cell.setStripe(model.accounts.first { $0.id == owner && owner != nil }.map { NSColor(model.color(of: $0)) })
            } else {
                cell.clear()
                cell.setStripe(nil)
            }
            return cell
        }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { MessageRowView() }

        // MARK: Glisser-déposer

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
            guard let s = summary(at: row) else { return nil }
            let item = NSPasteboardItem()
            item.setString(s.subject, forType: .string)
            return item
        }

        func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint,
                       forRowIndexes rowIndexes: IndexSet) {
            model.draggedMessages = rowIndexes.compactMap { summary(at: $0) }
        }

        func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint,
                       operation: NSDragOperation) {
            // Le dépôt sur un dossier est traité juste avant ; on oublie ensuite les messages glissés.
            DispatchQueue.main.async { [model] in model.draggedMessages = [] }
        }

        @objc func rowClicked() {
            guard let table, table.clickedRow >= 0, table.selectedRowIndexes == IndexSet(integer: table.clickedRow),
                  let s = summary(at: table.clickedRow) else { return }
            model.open(s)  // sans effet si ce message est déjà affiché
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !suppressSelection, let table else { return }
            let rows = table.selectedRowIndexes
            if rows.count > 1 { selectMany(rows); return }
            guard let row = rows.first else { model.clearSelection(); return }
            if let s = summary(at: row) { model.open(s) }
            model.prefetch([row + 1, row + 2, row + 3, row - 1].compactMap { summary(at: $0) })
        }
    }
}

/// Clavier de la liste : `J` / `K` (ou les flèches) pour se déplacer, `E` archiver, `#` ou ⌫ corbeille, `M` lu / non lu,
/// `Z` annuler le dernier déplacement,
/// `C` écrire, `R` répondre, `A` répondre à tous, `F` transférer.
private final class ListTableView: NSTableView {
    weak var model: AppModel?

    /// Édition › Copier, quand la liste a le clavier.
    @objc func copy(_ sender: Any?) { model?.copySelectedMessage() }

    override func keyDown(with event: NSEvent) {
        guard let chars = event.charactersIgnoringModifiers, event.modifierFlags.intersection([.command, .control, .option]).isEmpty else {
            return super.keyDown(with: event)
        }
        switch event.characters == "#" ? "#" : chars {
        case "j", "k":
            let target = selectedRow + (chars == "j" ? 1 : -1)
            guard target >= 0, target < numberOfRows else { return }
            selectRowIndexes(IndexSet(integer: target), byExtendingSelection: false)
            scrollRowToVisible(target)
        case "e": if !event.isARepeat { model?.move(toRole: "archive") }
        case "#", "\u{7F}": if !event.isARepeat { model?.move(toRole: "trash") }
        case "m": if !event.isARepeat { model?.toggleRead() }
        case "u": if !event.isARepeat { model?.unsubscribe() }
        case "z": if !event.isARepeat { model?.undoMove() }
        case "c": if !event.isARepeat { model?.writeMessage() }
        case "r": if !event.isARepeat { model?.answer(.reply) }
        case "a": if !event.isARepeat { model?.answer(.replyAll) }
        case "f": if !event.isARepeat { model?.answer(.forward) }
        case "h": if !event.isARepeat, model?.canSnooze == true { model?.openPalette(L("later.snooze")) }
        default:
            super.keyDown(with: event)
        }
    }
}

/// Ligne choisie : forme arrondie au pastel réglé (`ColorPrefs.selection`) ; jamais de surbrillance système.
private final class MessageRowView: NSTableRowView {
    override var isEmphasized: Bool { get { false } set {} }

    private var cellLook: RowLook { subviews.compactMap { $0 as? MessageCellView }.first?.look ?? RowLook() }

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        let look = cellLook
        guard !isSelected, let fill = look.background else { return }
        // Un point d'écart entre deux lignes colorées.
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 1), xRadius: Theme.R.row, yRadius: Theme.R.row)
        fill.setFill()
        shape.fill()
        guard let edge = look.edge else { return }
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        edge.setFill()
        NSRect(x: 0, y: 0, width: 4, height: bounds.height).fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    override func drawSelection(in dirtyRect: NSRect) {
        (cellLook.solid?.fill ?? ColorPrefs.shared.selection.fill).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: Theme.R.row, yRadius: Theme.R.row).fill()
    }

    override func drawSeparator(in dirtyRect: NSRect) {}

    override var isSelected: Bool { didSet { markCells() } }

    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        markCells()
    }

    private func markCells() {
        subviews.compactMap { $0 as? MessageCellView }.forEach { $0.chosen = isSelected }
    }

    override var isFlipped: Bool { true }
}

/// Couleurs d'une ligne : ordinaire, teintée par son étiquette, ou pleine (choisie, ou style « pleine »).
struct RowLook {
    /// Fond plein et son encre sombre.
    var solid: (fill: NSColor, ink: NSColor)?
    /// Étiquette d'une ligne colorée mais pas pleine.
    var tint: SelectionTint?
    var background: NSColor?
    var edge: NSColor?
    var colored = false

    /// Fond d'une pastille ou d'un avatar : seul le style « doux » (fond translucide) change sur une ligne teintée.
    func chip(_ style: ColorStyle, _ usual: NSColor) -> NSColor { tint != nil && style == .soft ? LabelRowColors.chip : usual }

    @MainActor static func make(label: FlagLabel?, chosen: Bool) -> RowLook {
        let prefs = ColorPrefs.shared
        let tint = prefs.labelRows == .none ? nil : label.map(LabelLook.tint)
        var look = RowLook()
        look.colored = tint != nil
        if chosen {
            if let tint, prefs.labelSelection {
                look.solid = (tint.fill, tint.ink)
            } else {
                look.solid = (prefs.selection.fill, prefs.selection.ink)
            }
            return look
        }
        guard let tint else { return look }
        if prefs.labelRows == .full {
            look.solid = (tint.fill, tint.ink)
            look.background = tint.fill
        } else {
            look.tint = tint
            look.background = LabelRowColors.fill(tint, style: prefs.labelRows)
            if prefs.labelRows == .edge { look.edge = LabelRowColors.edge(tint) }
        }
        return look
    }
}

/// Rangée d'un message : avatar aux initiales (point d'accent si non lu), expéditeur et date, objet.
final class MessageCellView: NSTableCellView {
    static var height: CGFloat { height(wide: false) }
    /// Ligne large (disposition verticale) : tout sur une ligne.
    static func height(wide: Bool) -> CGFloat {
        wide ? max(44, IconPrefs.shared.size.avatar + 12) : max(58, IconPrefs.shared.size.avatar + 26)
    }
    var wide = false { didSet { if wide != oldValue { tint(); needsLayout = true } } }
    private var subjectText = ""
    private var previewText: String?
    private let avatar = AvatarView()
    private let fromField = MessageCellView.label()
    private let dateField = MessageCellView.label()
    private let subjectField = MessageCellView.label()
    private let badge = BadgeView()
    private let labelPill = LabelPillView()
    private let stripe = NSBox()
    private var unread = false
    private var flagLabel: FlagLabel?
    private(set) var look = RowLook()
    /// Sur la ligne choisie, le texte passe en sombre sur le pastel.
    var chosen = false { didSet { tint() } }

    private func tint() {
        look = RowLook.make(label: flagLabel, chosen: chosen)
        avatar.look = look
        badge.look = look
        labelPill.look = look
        if let ink = look.solid?.ink {
            fromField.textColor = ink
            subjectField.textColor = ink.withAlphaComponent(0.85)
            dateField.textColor = ink.withAlphaComponent(0.75)
        } else {
            let colored = look.tint != nil
            fromField.textColor = unread ? NSColor(Theme.textStrong) : colored ? LabelRowColors.quiet : NSColor(Theme.textMuted)
            subjectField.textColor = unread ? NSColor(Theme.text) : colored ? LabelRowColors.quiet : NSColor(Theme.textSubtle)
            dateField.textColor = colored ? LabelRowColors.quiet : NSColor(Theme.textSubtle)
        }
        superview?.needsDisplay = true
        // Ligne large : « objet · début du texte », le début du texte plus discret.
        if wide, let previewText {
            let line = NSMutableAttributedString(string: subjectText, attributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: unread ? .semibold : .regular),
                .foregroundColor: subjectField.textColor ?? .labelColor,
            ])
            let quiet = look.solid?.ink.withAlphaComponent(0.7)
                ?? (look.tint != nil ? LabelRowColors.quiet.withAlphaComponent(0.9) : NSColor(Theme.textSubtle).withAlphaComponent(0.8))
            line.append(NSAttributedString(string: "  ·  " + previewText, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: quiet]))
            subjectField.attributedStringValue = line
        } else {
            subjectField.stringValue = subjectText
            subjectField.font = .systemFont(ofSize: 13, weight: wide && unread ? .semibold : .regular)
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        dateField.alignment = .right
        [avatar, fromField, dateField, subjectField, badge, labelPill, stripe].forEach(addSubview)
        stripe.boxType = .custom
        stripe.borderWidth = 0
        stripe.cornerRadius = 2
        stripe.isHidden = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    private static func label() -> NSTextField {
        let f = NSTextField(labelWithString: "")
        f.lineBreakMode = .byTruncatingTail
        f.usesSingleLineMode = true
        f.cell?.truncatesLastVisibleLine = true
        return f
    }

    /// Boîte commune : la couleur dit de quel compte vient le message.
    func setStripe(_ color: NSColor?) {
        stripe.isHidden = color == nil
        if let color { stripe.fillColor = color }
    }

    func clear() {
        fromField.stringValue = ""
        dateField.stringValue = ""
        subjectText = ""
        previewText = nil
        subjectField.stringValue = ""
        avatar.isHidden = true
        badge.show(.normal)
        labelPill.show(nil, due: nil)
        flagLabel = nil
        unread = false
        tint()
        setAccessibilityLabel(nil)
    }

    func configure(_ s: MessageSummary, showRecipient: Bool) {
        let unread = !s.flags.contains(.seen)
        self.unread = unread
        let recipient = s.toText.flatMap { $0.split(separator: ",").first.map { String($0).trimmingCharacters(in: .whitespaces) } }
        let sender = s.fromName ?? s.fromEmail ?? L("list.unknownSender")
        let who: String
        if showRecipient, let recipient, !recipient.isEmpty {
            who = L("list.to", recipient)
        } else {
            who = sender
        }
        let subject = s.subject.isEmpty ? L("list.noSubject") : s.subject
        let date = Self.dateText(s.sentAt)
        // Le nombre de messages réunis suit le nom.
        fromField.stringValue = s.threadCount > 1 ? "\(who)  (\(s.threadCount))" : who
        subjectText = subject
        previewText = s.preview
        dateField.stringValue = date
        fromField.font = .systemFont(ofSize: 13, weight: unread ? .bold : .medium)
        subjectField.font = .systemFont(ofSize: 13)
        dateField.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        flagLabel = s.flags.label
        tint()
        let person = showRecipient ? (recipient ?? sender) : sender
        avatar.isHidden = false
        avatar.show(
            initials: Identicon.initials(person),
            colorIndex: Identicon.colorIndex(for: showRecipient ? person : (s.fromEmail ?? person), count: Theme.palette.count), unread: unread)
        badge.show(s.verdict)
        labelPill.show(s.flags.label, due: s.due)
        setAccessibilityLabel([unread ? "•" : nil, badge.text, labelPill.accessibilityText, who, subject, date].compactMap { $0 }.joined(separator: ", "))
        needsLayout = true
    }

    override func layout() {
        super.layout()
        if wide { layoutWide(); return }
        let side = IconPrefs.shared.size.avatar + 4  // marge du point de non lu
        let textX: CGFloat = 8 + side + 8
        let top = (bounds.height - side) / 2
        let pad: CGFloat = 10
        let width = bounds.width
        stripe.frame = NSRect(x: look.edge == nil ? 1 : 5, y: 11, width: 4, height: 36)
        avatar.frame = NSRect(x: 8, y: top, width: side, height: side)
        avatar.needsDisplay = true
        let dateWidth = min(110, ceil((dateField.stringValue as NSString).size(withAttributes: [.font: dateField.font as Any]).width) + 6)
        dateField.frame = NSRect(x: width - pad - dateWidth, y: 11, width: dateWidth, height: 15)
        fromField.frame = NSRect(x: textX, y: 9, width: max(0, width - textX - pad - dateWidth - 8), height: 18)
        // Sur la ligne de l'objet : « Pub » ou « Suspect », puis l'étiquette ; le nom garde toute la largeur.
        let badgeWidth = badge.fittingWidth
        badge.frame = NSRect(x: textX, y: 32, width: badgeWidth, height: 16)
        var subjectX = badgeWidth > 0 ? textX + badgeWidth + 6 : textX
        let pillWidth = min(labelPill.fittingWidth, max(0, (width - subjectX - pad) * 0.75))
        labelPill.frame = NSRect(x: subjectX, y: 32, width: pillWidth, height: 16)
        if pillWidth > 0 { subjectX += pillWidth + 10 }
        subjectField.frame = NSRect(x: subjectX, y: 31, width: max(0, width - subjectX - pad), height: 18)
    }

    /// Une seule ligne : avatar, expéditeur (200 px), « Pub », objet et début du texte, étiquette, date.
    private func layoutWide() {
        let h = bounds.height, width = bounds.width, pad: CGFloat = 12
        let side = IconPrefs.shared.size.avatar + 4
        stripe.frame = NSRect(x: look.edge == nil ? 1 : 5, y: (h - 30) / 2, width: 4, height: 30)
        avatar.frame = NSRect(x: 8, y: (h - side) / 2, width: side, height: side)
        avatar.needsDisplay = true
        let textX = 8 + side + 10
        let dateWidth = max(56, min(110, ceil((dateField.stringValue as NSString).size(withAttributes: [.font: dateField.font as Any]).width) + 6))
        let dateX = width - pad - dateWidth
        dateField.frame = NSRect(x: dateX, y: (h - 15) / 2, width: dateWidth, height: 15)
        let fromWidth = min(200, max(0, (dateX - textX) * 0.35))
        fromField.frame = NSRect(x: textX, y: (h - 18) / 2, width: fromWidth, height: 18)
        var x = textX + fromWidth + 12
        let badgeWidth = badge.fittingWidth
        badge.frame = NSRect(x: x, y: (h - 16) / 2, width: badgeWidth, height: 16)
        if badgeWidth > 0 { x += badgeWidth + 6 }
        let pillWidth = min(labelPill.fittingWidth, max(0, (dateX - x) * 0.4))
        let pillX = dateX - 10 - pillWidth
        labelPill.frame = NSRect(x: pillX, y: (h - 16) / 2, width: pillWidth, height: 16)
        let end = pillWidth > 0 ? pillX - 10 : dateX - 10
        subjectField.frame = NSRect(x: x, y: (h - 18) / 2, width: max(0, end - x), height: 18)
    }

    // MARK: Dates (aujourd'hui : heure ; hier ; cette semaine : jour ; sinon : date courte)

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.timeStyle = .short; f.dateStyle = .none; return f
    }()
    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("EEE"); return f
    }()
    private static let shortFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateStyle = .short; f.timeStyle = .none; return f
    }()

    static func dateText(_ epoch: Int64, now: Date = Date(), calendar: Calendar = .current) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(epoch))
        if calendar.isDate(date, inSameDayAs: now) { return timeFormatter.string(from: date) }
        if calendar.isDateInYesterday(date) { return L("date.yesterday") }
        if let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day, days < 7, days > 0 {
            return weekdayFormatter.string(from: date)
        }
        return shortFormatter.string(from: date)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

/// Étiquette « Pub » ou « Suspect » devant l'objet.
private final class BadgeView: NSView {
    private var verdict = Verdict.normal
    private(set) var text: String?
    /// Sur une ligne pleine : encre sombre sur le pastel.
    var look = RowLook() { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }

    func show(_ verdict: Verdict) {
        self.verdict = verdict
        text = switch verdict {
        case .normal: nil
        case .ad: L("filter.badge.ad")
        case .suspect: L("filter.badge.suspect")
        }
        isHidden = text == nil
        needsDisplay = true
    }

    private static let font = NSFont.systemFont(ofSize: 10, weight: .bold)
    var fittingWidth: CGFloat {
        guard let text else { return 0 }
        return ceil((text as NSString).size(withAttributes: [.font: Self.font]).width) + 12
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let text else { return }
        let suspect = verdict == .suspect
        let style = ColorPrefs.shared.style(.list)
        let tile = style.tile(suspect ? Theme.red : Theme.orange)
        (look.solid?.ink.withAlphaComponent(0.14) ?? look.chip(style, NSColor(tile.fill))).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 4, yRadius: 4).fill()
        let color = look.solid?.ink ?? NSColor(tile.ink)
        (text as NSString).draw(at: NSPoint(x: 6, y: 2), withAttributes: [.font: Self.font, .foregroundColor: color])
    }
}

/// Cercle aux initiales (32 px à la taille normale) ; le point de non lu (10 px, cerné de la couleur de la carte) se pose en haut à droite.
private final class AvatarView: NSView {
    private var initials = ""
    private var colorIndex = 0
    private var unread = false
    /// Sur une ligne pleine : cercle et lettres dans l'encre sombre du pastel.
    var look = RowLook() { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }

    func show(initials: String, colorIndex: Int, unread: Bool) {
        self.initials = initials
        self.colorIndex = colorIndex
        self.unread = unread
        needsDisplay = true
    }

    /// Dessiné à chaque affichage : les couleurs suivent le thème sans rien à rafraîchir.
    override func draw(_ dirtyRect: NSRect) {
        let diameter = bounds.width - 4
        let circle = NSRect(x: 2, y: 2, width: diameter, height: diameter)
        let style = ColorPrefs.shared.style(.list)
        let tile = style.tile(Theme.palette[colorIndex])
        let solid = look.solid
        (solid?.ink.withAlphaComponent(0.14) ?? look.chip(style, NSColor(tile.fill))).setFill()
        NSBezierPath(ovalIn: circle).fill()
        let letters = solid?.ink ?? NSColor(tile.ink)
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12 * diameter / 32, weight: .bold), .foregroundColor: letters]
        let size = (initials as NSString).size(withAttributes: attributes)
        (initials as NSString).draw(at: NSPoint(x: circle.midX - size.width / 2, y: circle.midY - size.height / 2), withAttributes: attributes)
        guard unread else { return }
        // Le cerne prend la couleur du fond de la ligne ; sur le pastel, le point passe à l'encre sombre.
        (solid?.fill ?? look.background ?? NSColor(Theme.card)).setFill()
        NSBezierPath(ovalIn: NSRect(x: bounds.width - 12, y: 0, width: 12, height: 12)).fill()
        (solid?.ink ?? (look.tint != nil ? NSColor(Theme.textStrong) : NSColor(Theme.accent))).setFill()
        NSBezierPath(ovalIn: NSRect(x: bounds.width - 10, y: 2, width: 8, height: 8)).fill()
    }
}
