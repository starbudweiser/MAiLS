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
            window.setContentSize(NSSize(width: 1180, height: 760))
            window.centerOnPointerScreen()
            let center = NotificationCenter.default
            for name in [NSWindow.didResizeNotification, NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                         NSWindow.didExitFullScreenNotification] {
                center.addObserver(self, selector: #selector(windowChanged), name: name, object: window)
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
