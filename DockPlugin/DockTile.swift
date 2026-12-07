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
        // Appli quittée : le Dock laisse la tuile vide si le greffon ne dessine rien. On y pose l'icône de MAiLS.
        if let dockTile {
            let app = Bundle(for: MAiLSDockTile.self).bundleURL  // …/MAiLS.app/Contents/PlugIns/X.docktileplugin
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            let size = dockTile.size.width > 0 ? dockTile.size : NSSize(width: 128, height: 128)
            let view = NSImageView(frame: NSRect(origin: .zero, size: size))
            view.autoresizingMask = [.width, .height]
            // Le fichier lui-même : le greffon tourne chez le Dock, sans les services d'icônes de l'appli.
            view.image = NSImage(contentsOf: app.appendingPathComponent("Contents/Resources/AppIcon.icns"))
                ?? NSWorkspace.shared.icon(forFile: app.path)
            view.imageScaling = .scaleProportionallyUpOrDown
            dockTile.contentView = view
            dockTile.display()
        }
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
