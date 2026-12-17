import AppKit
import SwiftUI

struct MAiLSApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model: AppModel

    init() {
        _ = NSApplication.shared  // l’apparence a besoin de NSApp, pas encore créé à ce stade
        Appearance.saved.apply()
        do {
            _model = State(initialValue: try AppModel.makeDefault())
            Task { @MainActor in Updater.shared.checkIfDue() }
        } catch {
            // Sans base de données l'appli ne peut rien faire : on le dit clairement plutôt que d'ouvrir une fenêtre vide.
            fputs("MAiLS : impossible d'ouvrir la base de données : \(error)\n", stderr)
            exit(1)
        }
    }

    var body: some Scene {
        Window(Brand.name, id: "main") {
            RootView().environment(model)
        }
        .defaultSize(width: 1180, height: 760)
        .defaultLaunchBehavior(.presented)  // la fenêtre principale s'ouvre à chaque lancement, même si elle était fermée
        .restorationBehavior(.disabled)
        .windowResizability(.contentMinSize)  // la taille choisie par l'utilisateur ne change jamais d'elle-même
        .windowStyle(.hiddenTitleBar)
        .commands {
            // Dans les menus, le nom reste en texte normal (règle Socle).
            CommandGroup(replacing: .appInfo) {
                Button(L("menu.about")) { About.show() }
                }
            UpdateCommands()
            CommandGroup(replacing: .newItem) {
                Button(L("compose.new")) { model.writeMessage() }.keyboardShortcut("n").disabled(!model.canCompose)
            }
            CommandGroup(after: .textEditing) {
                Button(L("menu.palette")) { model.openPalette() }.keyboardShortcut("k")
                // Dans le panneau d'écriture, ⌘F cherche dans le texte du message.
                Button(L("menu.search")) { if model.compose.isOpen { model.compose.openFind(replace: false) } else { model.focusSearch() } }
                    .keyboardShortcut("f")
                Button(L("menu.findReplace")) { model.compose.openFind(replace: true) }
                    .keyboardShortcut("f", modifiers: [.command, .option]).disabled(!model.compose.isOpen)
                Button(L("menu.jump")) { model.focusJump() }.keyboardShortcut("j")
            }
            CommandGroup(replacing: .sidebar) {
                Button(model.sidebarHidden ? L("sidebar.show") : L("sidebar.hide")) { model.toggleSidebar() }
                    .keyboardShortcut("s", modifiers: [.command, .option])
                Button(LayoutPrefs.shared.vertical ? L("layout.menu.classic") : L("layout.menu.vertical")) { LayoutPrefs.shared.toggle() }
                    .keyboardShortcut("o", modifiers: [.command, .option]).disabled(model.inMode)
                if !model.modes.enabled.isEmpty {
                    Divider()
                    ForEach(Array(model.modes.choices.enumerated()), id: \.element) { index, mode in
                        Button(mode.title) { model.setMode(mode) }
                            .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                            .disabled(model.showSignatures || model.compose.isOpen)
                    }
                }
            }
            CommandMenu(L("menu.message")) {
                Button(L("compose.reply")) { model.answer(.reply) }.keyboardShortcut("r").disabled(!model.canAnswer)
                Button(L("compose.replyAll")) { model.answer(.replyAll) }
                    .keyboardShortcut("r", modifiers: [.command, .shift]).disabled(!model.canAnswer)
                Button(L("compose.forward")) { model.answer(.forward) }
                    .keyboardShortcut("f", modifiers: [.command, .shift]).disabled(!model.canAnswer)
                Divider()
                Button(L("action.archive")) { model.move(toRole: "archive") }
                    .keyboardShortcut("a", modifiers: [.command, .control]).disabled(!model.canMove(toRole: "archive"))
                Button(model.canDeleteForever ? L("delete.menu") : L("action.trash")) { model.move(toRole: "trash") }
                    .keyboardShortcut(.delete, modifiers: .command).disabled(!model.canMove(toRole: "trash") || model.keyboardBlocked)
                Button(L("action.junk")) { model.move(toRole: "junk") }
                    .keyboardShortcut("j", modifiers: [.command, .shift]).disabled(!model.canMove(toRole: "junk") || model.keyboardBlocked)
                Button(L("action.inbox")) { model.move(toRole: "inbox") }.disabled(!model.canMove(toRole: "inbox"))
                Button(L("sort.menu.move")) { model.sorting.picking = true }
                    .keyboardShortcut("m", modifiers: [.command, .shift]).disabled(model.selectedMessage == nil || model.showSignatures)
                Divider()
                Button(model.selectedIsRead ? L("action.markUnread") : L("action.markRead")) { model.toggleRead() }
                    .keyboardShortcut("u", modifiers: [.command, .shift]).disabled(model.selectedMessage == nil && !model.hasBulk || model.showSignatures)
                Menu(L("label.menu")) { LabelItems(model: model) }.disabled(!model.canLabel)
                Divider()
                Menu(L("later.snooze")) { SnoozeItems(model: model) }.disabled(!model.canSnooze)
                Menu(L("later.remind")) { FollowUpItems(model: model) }.disabled(!model.canSnooze)
                Divider()
                Button(L("print.menu")) { MessagePrinter.print(model) }
                    .keyboardShortcut("p").disabled(!model.readerIsReady || model.keyboardBlocked)
                Button(L("pdf.menu")) { model.exporting = true }
                    .keyboardShortcut("e", modifiers: [.command, .shift]).disabled(model.selectedMessage == nil || model.showSignatures)
                Divider()
                Button(L("filter.unsubscribe")) { model.unsubscribe() }.disabled(!model.canUnsubscribe)
                Button(L("filter.block.menu")) { model.requestBlock() }
                    .keyboardShortcut("b", modifiers: [.command, .shift]).disabled(model.senderToBlock == nil)
                Button(model.selectedIsAd ? L("filter.notAd") : L("filter.isAd")) { model.toggleAd() }
                    .disabled(model.selectedMessage == nil)
                Divider()
                Button(L("delete.empty.menu.trash")) { if let trash = model.currentTrash { model.askEmpty(trash) } }
                    .disabled((model.currentTrash?.messageCount ?? 0) == 0 || model.keyboardBlocked)
                Divider()
                Button(L("action.undoMove")) { model.undoMove() }
                    .keyboardShortcut("z", modifiers: [.command, .option]).disabled(model.undoableMoves.isEmpty)
            }
            CommandGroup(before: .windowList) {
                Button(model.showSignatures ? L("sig.backToMail") : L("sig.menu")) {
                    if model.showSignatures { model.closeSignatures() } else { model.openSignatures() }
                }
                .keyboardShortcut("g", modifiers: [.command, .shift])
            }
            CommandMenu(L("menu.account")) {
                Button(L("menu.refresh")) { model.refresh() }.keyboardShortcut("n", modifiers: [.command, .shift])
                Divider()
                Button(L("menu.addAccount")) { model.editedAccount = nil; model.setupError = nil; model.showSetup = true }
                Button(L("menu.editAccount")) { model.editedAccount = model.account; model.setupError = nil; model.showSetup = true }
                    .disabled(model.account == nil)
                Button(L("menu.removeAccount")) { model.showRemoveConfirmation = true }.disabled(model.account == nil)
                Divider()
                Button(L("folder.new")) { model.askNewFolder() }.keyboardShortcut("n", modifiers: [.command, .option]).disabled(model.account == nil)
                Button(L("folder.rename")) { if let folder = model.selectedFolder { model.askRename(folder) } }
                    .disabled(model.selectedFolder.map { !model.canRenameFolder($0) } ?? true)
                Divider()
                Button(L("favorites.menu")) { model.importAppleFavorites() }.disabled(model.account == nil)
            }
        }
        Settings { SettingsView().environment(model) }
    }
}

/// « Rechercher les mises à jour… » : ouvre les réglages, où le résultat s'affiche, et lance la recherche.
struct UpdateCommands: Commands {
    @Environment(\.openSettings) private var openSettings

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button(L("menu.checkUpdate")) {
                openSettings()
                Task { await Updater.shared.check() }
            }
        }
    }
}
