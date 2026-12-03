import AppKit
import os

/// Greffon de tuile du Dock : affiche le nombre que lui envoie MAiLS (ou son agent), même appli quittée.
/// Chargé par le Dock quand MAiLS y est gardée ; il ne lit rien et ne se connecte à rien.
@objc(MAiLSDockTile)
final class MAiLSDockTile: NSObject, NSDockTilePlugIn {
    private var tile: NSDockTile?
    private var observer: NSObjectProtocol?

    func setDockTile(_ dockTile: NSDockTile?) {
        tile = dockTile
        if let observer { DistributedNotificationCenter.default().removeObserver(observer); self.observer = nil }
        guard dockTile != nil, let id = Bundle(for: MAiLSDockTile.self).bundleIdentifier, id.hasSuffix(".dockplugin") else { return }
        let name = Notification.Name(id.dropLast(".dockplugin".count) + ".unread")
        observer = DistributedNotificationCenter.default().addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
            // N'importe quel programme peut envoyer ce nom : seul un nombre court est affiché.
            let text = note.object as? String ?? ""
            let value = Int(text).flatMap { $0 > 0 && $0 < 1_000_000 ? String($0) : nil }
            Logger(subsystem: "fr.stephan.mails", category: "tuile").notice("pastille reçue : \(value ?? "vide", privacy: .public)")
            MainActor.assumeIsolated {
                self?.tile?.badgeLabel = value
                self?.tile?.display()
            }
        }
    }
}
