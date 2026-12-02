import AppKit
import MAiLSCore

/// Fermer la fenêtre ne quitte pas l'appli : elle continue de recevoir le courrier. ⌘Q la quitte.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

enum DockBadge {
    /// Nombre de messages non lus de la boîte de réception, sur l'icône du Dock.
    @MainActor static func show(_ folders: [FolderSummary]) {
        let unread = folders.first { $0.role == "inbox" }?.unreadCount ?? 0
        NSApp.dockTile.badgeLabel = unread > 0 ? String(unread) : nil
    }
}
