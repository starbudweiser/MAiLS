import AppKit
import MAiLSCore

/// Ce qu'attend la touche suivante, après F ou ⇧F.
enum LabelKey: Equatable { case label, due }

/// Étiquettes d'action (maquette `maquettes/priorites_sons.html`, B) : la couleur part au serveur, l'échéance reste ici.
extension AppModel {
    var canLabel: Bool { !showSignatures && (selectedMessage != nil || hasBulk) }

    /// L'étiquette de la ligne choisie (rien en sélection multiple).
    var selectedLabel: FlagLabel? { hasBulk ? nil : selectedMessage?.flags.label }

    func labelSelected(_ label: FlagLabel?, sound: Bool = true) {
        guard canLabel else { return }
        let rows = hasBulk ? bulk : selectedMessage.map { [$0] } ?? []
        if hasBulk {
            bulk = bulk.map { row in var row = row; row.flags = row.flags.with(label: label); return row }
        } else if let message = selectedMessage {
            updateSelectedFlags(message.flags.with(label: label))
        }
        if sound { Sounds.play(label == nil ? .undo : .label) }
        Task {
            for (folder, uids) in await labelTargets(rows) {
                guard let account = accountID(ofFolder: folder), let session = sessions[account] else { continue }
                _ = try? await session.perform(.label(label), folderID: folder, uids: uids)
            }
            if label == nil { try? await store.setDue(nil, messageIDs: await labelMessageIDs(rows)) }
            await refreshLater()
            if case .labeled = box { reloadList() }
        }
    }

    /// Échéance de l'étiquette ; sans étiquette, le message reçoit « À répondre ».
    func setDueSelected(_ due: Date?) {
        guard canLabel else { return }
        let rows = hasBulk ? bulk : selectedMessage.map { [$0] } ?? []
        if due != nil, rows.contains(where: { $0.flags.label == nil }) {
            let unlabeled = rows.filter { $0.flags.label == nil }
            Task {
                for (folder, uids) in await labelTargets(unlabeled) {
                    guard let account = accountID(ofFolder: folder), let session = sessions[account] else { continue }
                    _ = try? await session.perform(.label(.reply), folderID: folder, uids: uids)
                }
            }
        }
        Sounds.play(.label)
        Task {
            let ids = await labelMessageIDs(rows)
            guard !ids.isEmpty else { return showSendToast(L("later.noID")) }
            try? await store.setDue(due, messageIDs: ids)
            if let due { showSendToast(L("label.due.set", due.formatted(date: .abbreviated, time: .omitted))) }
            await refreshLater()
            reloadList()
        }
    }

    /// « Fait » : l'étiquette et l'échéance s'en vont, et un message de la Réception part aux Archives.
    func doneSelected() {
        guard canLabel, selectedLabel != nil || hasBulk else { return }
        let archive = !hasBulk && messageFolder?.role == "inbox" && canMove(toRole: "archive")
        Sounds.play(.done)
        labelSelected(nil, sound: false)
        if archive { move(toRole: "archive") }
    }

    /// La touche qui suit F ou ⇧F. Rend vrai si elle a servi.
    func handleLabelKey(_ character: String) -> Bool {
        guard let pending = labelKey else { return false }
        labelKey = nil
        compose.toast = nil
        switch pending {
        case .label:
            if character == "0" { labelSelected(nil); return true }
            guard let n = Int(character), let label = FlagLabel(rawValue: n) else { return false }
            labelSelected(label)
        case .due:
            if character == "0" { setDueSelected(nil); return true }
            let choices = MailStore.dueChoices(now: Date(), calendar: .current)
            guard let n = Int(character), (1...choices.count).contains(n) else { return false }
            setDueSelected(choices[n - 1].date)
        }
        return true
    }

    func askLabelKey(_ kind: LabelKey) {
        guard canLabel else { return }
        labelKey = kind
        let hint: String
        switch kind {
        case .label:
            hint = FlagLabel.allCases.map { "\($0.rawValue) \(LabelNames.name($0))" }.joined(separator: " · ") + " · 0 " + L("label.none")
        case .due:
            hint = MailStore.dueChoices(now: Date(), calendar: .current).enumerated()
                .map { "\($0.offset + 1) \(L("label.due.\($0.element.key)"))" }.joined(separator: " · ") + " · 0 " + L("label.due.none")
        }
        showSendToast(hint)
        Task {
            try? await Task.sleep(for: .seconds(4))
            if labelKey == kind { labelKey = nil }
        }
    }

    /// Une étiquette proposée d'après le message ouvert, s'il n'en porte pas.
    var labelSuggestion: FlagLabel? {
        guard selectedLabel == nil, !hasBulk, let message = selectedMessage, case .ready(let readable, _) = reader else { return nil }
        guard message.flags.label == nil else { return nil }
        return LabelSuggester.suggest(subject: message.subject, text: readable.readingText)
    }

    private func labelTargets(_ rows: [MessageSummary]) async -> [(Int64, [UInt32])] {
        if hasBulk { return await bulkUIDs(rows).map { ($0.key, $0.value) } }
        guard let row = rows.first, let folderID = messageFolderID else { return [] }
        return [(folderID, await rowUIDs(row, folderID: folderID, uid: row.uid))]
    }

    private func labelMessageIDs(_ rows: [MessageSummary]) async -> [String] {
        var ids: [String] = []
        for (folder, uids) in await labelTargets(rows) { ids += (try? await store.messageIDs(folderID: folder, uids: uids)) ?? [] }
        return ids
    }
}

/// Noms des étiquettes : ceux de l'utilisateur, sinon ceux de MAiLS dans sa langue.
enum LabelNames {
    private static func key(_ label: FlagLabel) -> String { "label.name.\(label.rawValue)" }

    static func name(_ label: FlagLabel) -> String {
        let custom = UserDefaults.standard.string(forKey: key(label))?.trimmingCharacters(in: .whitespaces) ?? ""
        return custom.isEmpty ? L("label.default.\(label.rawValue)") : custom
    }

    static func rename(_ label: FlagLabel, to name: String) {
        let clean = name.trimmingCharacters(in: .whitespaces)
        if clean.isEmpty || clean == L("label.default.\(label.rawValue)") {
            UserDefaults.standard.removeObject(forKey: key(label))
        } else {
            UserDefaults.standard.set(String(clean.prefix(30)), forKey: key(label))
        }
    }
}
