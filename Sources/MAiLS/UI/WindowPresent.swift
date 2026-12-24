import AppKit

extension NSWindow {
    /// Version Dev lancée sur le faux compte d'essai ; lancée à la main, elle se comporte comme la version installée.
    static let isAutomatedTest = Bundle.main.bundleIdentifier?.hasSuffix(".dev") == true
        && ProcessInfo.processInfo.environment["MAILS_DEV_ACCOUNT"] != nil

    /// Met la fenêtre au premier plan même si l'appli (accessoire, sans Dock) n'est pas encore active : depuis un menu ou un
    /// panneau, l'activation est asynchrone et `makeKeyAndOrderFront` seul laisse la première fenêtre invisible.
    @MainActor func present() {
        // Essai automatique : la fenêtre se place derrière les autres, sans prendre le focus.
        guard !Self.isAutomatedTest else { return orderBack(nil) }
        NSApp.activate()
        orderFrontRegardless()
        makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { [weak self] in // activation pas encore effective : on la redemande au tour suivant
            guard let self, self.isVisible, !self.isKeyWindow else { return }
            NSApp.activate()
            self.makeKeyAndOrderFront(nil)
        }
    }
}
