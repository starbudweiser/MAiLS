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
            // Échap ferme la réponse du Flux même depuis son champ.
            if event.keyCode == 53, model.modes.current == .flux, model.modes.fluxReply != nil {
                model.modes.fluxReply = nil
                window.makeFirstResponder(nil)
                return true
            }
            // Dans un champ, ⌘⌫ efface le début de ligne : le menu « Corbeille » ne doit pas le prendre.
            guard isDelete, modifiers == .command else { return false }
            text.keyDown(with: event)
            return true
        }
        guard !model.keyboardBlocked else { return false }
        if model.inMode { return handleMode(event, model, modifiers: modifiers, isDelete: isDelete, isUndo: isUndo) }
        if handleLabel(event, model, modifiers: modifiers) { return true }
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

extension KeyMonitor {
    /// Touches des chiffres 1 à 9 puis 0, par position (AZERTY compris, avec ou sans Maj).
    private static let digitKeys: [UInt16: String] = [18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9", 29: "0",
                                                      83: "1", 84: "2", 85: "3", 86: "4", 87: "5", 88: "6", 89: "7", 91: "8", 92: "9", 82: "0"]

    /// F : étiquette, puis un chiffre ; ⇧F : échéance, puis un chiffre ; ⌥F : fait. Échap renonce.
    private static func handleLabel(_ event: NSEvent, _ model: AppModel, modifiers: NSEvent.ModifierFlags) -> Bool {
        if model.labelKey != nil {
            if event.keyCode == 53 { model.labelKey = nil; model.compose.toast = nil; return true }
            if let digit = digitKeys[event.keyCode], modifiers.subtracting(.shift).isEmpty { return model.handleLabelKey(digit) }
            model.labelKey = nil
            model.compose.toast = nil
        }
        guard event.keyCode == 3, !event.isARepeat, model.canLabel else { return false }
        switch modifiers {
        case []: model.askLabelKey(.label)
        case .shift: model.askLabelKey(.due)
        case .option: model.doneSelected()
        default: return false
        }
        return true
    }

    /// Les touches propres aux trois modes (rappelées par leur fiche « ? »).
    private static func handleMode(_ event: NSEvent, _ model: AppModel, modifiers: NSEvent.ModifierFlags, isDelete: Bool, isUndo: Bool) -> Bool {
        let escape: UInt16 = 53, enter: UInt16 = 36, right: UInt16 = 124, down: UInt16 = 125, up: UInt16 = 126
        let modes = model.modes
        if modes.explaining != nil {
            guard event.keyCode == escape || event.keyCode == enter else { return modifiers.isEmpty }
            modes.explaining = nil
            return true
        }
        if event.keyCode == escape {
            if modes.current == .flux, modes.fluxReply != nil { modes.fluxReply = nil }
            else if modes.openedCard != nil { model.closeCard() }
            else { model.leaveMode() }
            return true
        }
        // Réponse ouverte : aucune lettre ne doit agir sur le courrier, même si le champ a perdu le clavier.
        if modes.current == .flux, modes.fluxReply != nil { return false }
        if modes.current == .people, modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == "o" {
            if let last = modes.exchange.last { model.showInList(last) }
            return true
        }
        // Pendant le compte à rebours d'un envoi, ⌘Z annule l'envoi (le bandeau le dit).
        if isUndo, model.countingDown != nil { return false }
        if modes.current == .flux, isUndo || (modifiers.isEmpty && event.charactersIgnoringModifiers == "z") {
            model.fluxUndo()
            return true
        }
        if modes.current == .flux, isDelete, modifiers.isEmpty || modifiers == .command {
            if !event.isARepeat { model.fluxMove(role: "trash") }
            return true
        }
        guard modifiers.isEmpty, !event.isARepeat else { return false }
        if modes.current == .people, event.keyCode == up || event.keyCode == down {
            model.movePerson(event.keyCode == up ? -1 : 1)
            return true
        }
        if modes.current == .flux, event.keyCode == right {
            model.fluxSkip()
            return true
        }
        switch (modes.current, event.charactersIgnoringModifiers?.lowercased()) {
        case (_, "c"): model.writeMessage()
        case (.flux, "e"): model.fluxMove(role: "archive")
        case (.flux, "h"): model.fluxSnooze()
        case (.flux, "r"): model.fluxStartReply()
        default: return false
        }
        return true
    }
}

extension AppModel {
    /// Une feuille, une confirmation ou un panneau est ouvert : les touches ne touchent pas au courrier dessous.
    var keyboardBlocked: Bool {
        showSignatures || compose.isOpen || showSetup || showPalette || pickingSnooze || blockRequest != nil
            || confirmingUnsubscribe != nil || pendingCodeSave != nil || showRemoveConfirmation || sorting.picking
            || exporting || mailto != nil || agent.pending != nil || pendingBulkRole != nil || pendingDelete != nil || pendingFolderDelete != nil || folderCreation != nil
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
