import AppKit
import MAiLSCore

/// Fermer la fenêtre ne quitte pas l'appli : elle continue de recevoir le courrier. ⌘Q la quitte.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        Notifier.shared.install()
        AppModel.clearPreviews()
        BackgroundBadge.shared.refresh()
    }
    func applicationWillTerminate(_ notification: Notification) {
        AppModel.clearPreviews()
        BackgroundBadge.shared.repeatCount()  // le greffon garde le dernier nombre une fois l'appli quittée
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

enum DockBadge {
    /// Nombre de messages non lus des boîtes de réception, tous comptes, sur l'icône du Dock.
    @MainActor private static var shown = -1

    @MainActor static func show(_ accounts: [[FolderSummary]]) {
        let unread = accounts.reduce(0) { $0 + ($1.first { $0.role == "inbox" }?.unreadCount ?? 0) }
        guard unread != shown else { return }
        shown = unread
        NSApp.dockTile.badgeLabel = unread > 0 ? String(unread) : nil
        BackgroundBadge.shared.appCounted(unread)
    }
}
