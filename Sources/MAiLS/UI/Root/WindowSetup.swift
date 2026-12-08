import AppKit
import SwiftUI

/// Fenêtre sans barre de titre : le contenu passe dessous, les boutons de fenêtre sont calés sur la rangée du haut du panneau
/// (centre à 31 px du haut ; 30 px et départ à 20 px quand la barre latérale est masquée).
struct WindowConfigurator: NSViewRepresentable {
    let sidebarHidden: Bool
    /// Bandeau de 52 px des modes.
    var modeHeader = false

    func makeNSView(context: Context) -> ConfigView { ConfigView() }
    func updateNSView(_ view: ConfigView, context: Context) {
        view.sidebarHidden = sidebarHidden
        view.modeHeader = modeHeader
        view.placeButtons()
    }

    final class ConfigView: NSView {
        var sidebarHidden = false
        var modeHeader = false
        private var done = false
        /// Hauteur et largeur du conteneur des boutons : étroit, pour ne pas prendre les clics de la barre d'outils.
        private static let containerSize = NSSize(width: 96, height: 52)

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, !done else { return }
            done = true
            window.styleMask.insert(.fullSizeContentView)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden  // le titre reste défini (Mission Control, menu Fenêtre)
            window.titlebarSeparatorStyle = .none
            window.isMovableByWindowBackground = false
            window.minSize = NSSize(width: 1100, height: 640)
            // Écart à Socle demandé par Stéphan (08/12/2026) : taille ET place retenues ; centrée seulement sans place
            // connue ou quand l'écran de la dernière place n'est plus là.
            if let frame = Self.savedFrame(fitting: window) {
                window.setFrame(frame, display: false)
            } else {
                window.setContentSize(Self.savedSize(fitting: window))
                window.centerOnPointerScreen()
            }
            let center = NotificationCenter.default
            for name in [NSWindow.didResizeNotification, NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                         NSWindow.didExitFullScreenNotification] {
                center.addObserver(self, selector: #selector(windowChanged), name: name, object: window)
            }
            for name in [NSWindow.willEnterFullScreenNotification, NSWindow.didEnterFullScreenNotification,
                         NSWindow.willExitFullScreenNotification, NSWindow.didExitFullScreenNotification] {
                center.addObserver(self, selector: #selector(fullScreenChanged(_:)), name: name, object: window)
            }
            LayoutPrefs.shared.fullScreen = window.styleMask.contains(.fullScreen)
            // Fin d'un redimensionnement à la souris, ou changement d'un coup (bouton vert, menu Fenêtre).
            for name in [NSWindow.didEndLiveResizeNotification, NSWindow.didResizeNotification, NSWindow.didMoveNotification] {
                center.addObserver(self, selector: #selector(saveSize), name: name, object: window)
            }
            // macOS remet parfois la barre à sa hauteur sans prévenir : on surveille son cadre.
            if let container = window.standardWindowButton(.closeButton)?.superview?.superview {
                container.postsFrameChangedNotifications = true
                center.addObserver(self, selector: #selector(windowChanged), name: NSView.frameDidChangeNotification, object: container)
            }
            DispatchQueue.main.async { [weak self] in
                self?.placeButtons()
                self?.window?.makeFirstResponder(nil)  // aucun champ n'a le clavier à l'ouverture
            }
        }

        /// Taille seule (anciennes versions) ; cadre complet : taille et place.
        private static let sizeKey = "windowContentSize"
        private static let frameKey = "windowFrame"

        /// Dernier cadre, ramené dans l'écran qui en contient la plus grande part ; `nil` si aucun écran ne le touche assez.
        static func savedFrame(fitting window: NSWindow) -> NSRect? {
            guard let text = UserDefaults.standard.string(forKey: frameKey) else { return nil }
            var frame = NSRectFromString(text)
            guard frame.width > 0, frame.height > 0 else { return nil }
            let shared: (NSScreen) -> CGFloat = { screen in
                let common = screen.visibleFrame.intersection(frame)
                return common.isNull ? 0 : common.width * common.height
            }
            guard let screen = NSScreen.screens.max(by: { shared($0) < shared($1) }),
                  shared(screen) >= 0.25 * frame.width * frame.height else { return nil }
            let area = screen.visibleFrame
            frame.size.width = min(max(frame.width, window.minSize.width), area.width)
            frame.size.height = min(max(frame.height, window.minSize.height), area.height)
            frame.origin.x = min(max(frame.minX, area.minX), area.maxX - frame.width)
            frame.origin.y = min(max(frame.minY, area.minY), area.maxY - frame.height)
            return frame
        }

        static func savedSize(fitting window: NSWindow) -> NSSize {
            let fallback = NSSize(width: 1180, height: 760)
            guard let text = UserDefaults.standard.string(forKey: sizeKey) else { return fallback }
            let saved = NSSizeFromString(text)
            guard saved.width > 0, saved.height > 0 else { return fallback }
            let area = (NSScreen.main ?? window.screen)?.visibleFrame.size ?? saved
            return NSSize(width: min(max(saved.width, window.minSize.width), area.width),
                          height: min(max(saved.height, window.minSize.height), area.height - 28))
        }

        @objc private func saveSize() {
            guard let window, !window.inLiveResize, !window.styleMask.contains(.fullScreen) else { return }
            UserDefaults.standard.set(NSStringFromSize(window.contentRect(forFrameRect: window.frame).size), forKey: Self.sizeKey)
            UserDefaults.standard.set(NSStringFromRect(window.frame), forKey: Self.frameKey)
        }

        /// Les titres reprennent la place des boutons dès l'entrée en plein écran, et la rendent dès la sortie.
        @objc private func fullScreenChanged(_ note: Notification) {
            let entering = note.name == NSWindow.willEnterFullScreenNotification || note.name == NSWindow.didEnterFullScreenNotification
            if LayoutPrefs.shared.fullScreen != entering { LayoutPrefs.shared.fullScreen = entering }
        }

        @objc private func windowChanged() {
            DispatchQueue.main.async { [weak self] in self?.placeButtons() }
        }

        func placeButtons() {
            guard let window, !window.styleMask.contains(.fullScreen), let close = window.standardWindowButton(.closeButton),
                  let bar = close.superview, let container = bar.superview else { return }
            let size = Self.containerSize
            let frame = NSRect(x: 0, y: window.frame.height - size.height, width: size.width, height: size.height)
            if container.frame != frame { container.frame = frame }
            if bar.frame != container.bounds { bar.frame = container.bounds }
            let left: CGFloat = modeHeader ? 14 : sidebarHidden ? 20 : 22
            let centerFromTop: CGFloat = modeHeader ? 26 : sidebarHidden ? 30 : 31
            for (i, kind) in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].enumerated() {
                guard let button = window.standardWindowButton(kind) else { continue }
                let origin = NSPoint(x: left + CGFloat(i) * 23, y: size.height - centerFromTop - button.frame.height / 2)
                if button.frame.origin != origin { button.setFrameOrigin(origin) }
            }
        }
    }
}

extension NSWindow {
    /// Centre exactement la fenêtre sur l'écran du pointeur, dans sa zone utile (règle de lancement centré).
    @MainActor func centerOnPointerScreen() {
        let pointer = NSEvent.mouseLocation
        let target = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? screen ?? NSScreen.main
        guard let area = target?.visibleFrame else { return }
        setFrameOrigin(NSPoint(x: area.midX - frame.width / 2, y: area.midY - frame.height / 2))
    }
}
