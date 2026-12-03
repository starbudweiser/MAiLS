import AppKit

/// Les touches d'Apple Mail qui doivent marcher partout dans la fenêtre principale : ⌫, ⌦ et ⌘Z, sans les voler à la saisie.
@MainActor
enum KeyMonitor {
    private static var monitor: Any?

    static func install(_ model: AppModel) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak model] event in
            // Le moniteur est toujours appelé sur le fil principal.
            nonisolated(unsafe) let event = event
            let used = MainActor.assumeIsolated { model.map { handle(event, $0) } ?? false }
            return used ? nil : event
        }
    }

    private static func handle(_ event: NSEvent, _ model: AppModel) -> Bool {
        guard let window = event.window, window.title == Brand.name else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let backspace: UInt16 = 51, forwardDelete: UInt16 = 117
        let isDelete = event.keyCode == backspace || event.keyCode == forwardDelete
        let isUndo = modifiers == .command && event.charactersIgnoringModifiers?.lowercased() == "z"
        if let text = window.firstResponder as? NSTextView, text.isEditable {
            // Dans un champ, ⌘⌫ efface le début de ligne : le menu « Corbeille » ne doit pas le prendre.
            guard isDelete, modifiers == .command else { return false }
            text.keyDown(with: event)
            return true
        }
        guard !model.keyboardBlocked else { return false }
        if isDelete, modifiers.isEmpty || modifiers == .command {
            guard model.canMove(toRole: "trash") else { return false }
            if !event.isARepeat { model.move(toRole: "trash") }
            return true
        }
        if isUndo, !model.undoableMoves.isEmpty {
            model.undoMove()
            return true
        }
        return false
    }
}

extension AppModel {
    /// Une feuille, une confirmation ou un panneau est ouvert : les touches ne touchent pas au courrier dessous.
    var keyboardBlocked: Bool {
        showSignatures || compose.isOpen || showSetup || showPalette || pickingSnooze || blockRequest != nil
            || confirmingUnsubscribe != nil || pendingCodeSave != nil || showRemoveConfirmation || sorting.picking
            || exporting || mailto != nil || agent.pending != nil || pendingBulkRole != nil
    }

    /// ⌘C sur la liste : l'essentiel du message choisi.
    func copySelectedMessage() {
        guard let message = selectedMessage else { return }
        let sender = [message.fromName, message.fromEmail.map { "<\($0)>" }].compactMap { $0 }.joined(separator: " ")
        let date = Date(timeIntervalSince1970: TimeInterval(message.sentAt)).formatted(date: .long, time: .shortened)
        let text = [L("reader.from") + " " + sender, message.subject, date].joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
