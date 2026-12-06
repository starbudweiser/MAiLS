import Foundation
import MAiLSCore

/// Reporter et suivre. Tout reste sur ce Mac : le message ne bouge pas sur le serveur.
extension AppModel {
    var snoozeChoices: [(preset: SendSchedule.Preset, date: Date)] {
        SendSchedule.presets(now: Date(), calendar: .current, tonightHour: 18)
    }

    var canSnooze: Bool { !showSignatures && selectedMessage != nil }
    var selectedIsSnoozed: Bool { box == .snoozed }
    var selectedNeedsFollowUp: Bool { box == .followUp }

    /// Les identifiants de la ligne choisie (toute la conversation si elle est regroupée).
    private func selectedMessageIDs() async -> [String] {
        guard let row = selectedMessage, let folderID = messageFolderID else { return [] }
        let uids = await rowUIDs(row, folderID: folderID, uid: row.uid)
        return (try? await store.messageIDs(folderID: folderID, uids: uids)) ?? []
    }

    func snoozeSelected(until date: Date) {
        guard canSnooze else { return }
        Task {
            let ids = await selectedMessageIDs()
            guard !ids.isEmpty else { return showSendToast(L("later.noID")) }
            do { try await store.snooze(ids, until: date) } catch { return showSendToast(L("later.failed")) }
            showSendToast(L("later.snoozed", date.formatted(date: .abbreviated, time: .shortened)))
            advanceAndReload()
            await refreshLater()
        }
    }

    func unsnoozeSelected() {
        Task {
            try? await store.unsnooze(await selectedMessageIDs())
            advanceAndReload()
            await refreshLater()
        }
    }

    /// Rappel dans `days` jours si personne n'a répondu d'ici là.
    func followUpSelected(days: Int) {
        guard canSnooze, let due = Calendar.current.date(byAdding: .day, value: days, to: Date()) else { return }
        Task {
            guard let id = await selectedMessageIDs().last else { return showSendToast(L("later.noID")) }
            do { try await store.followUp(id, due: due) } catch { return showSendToast(L("later.failed")) }
            showSendToast(L("later.followUp.set", due.formatted(date: .abbreviated, time: .omitted)))
            await refreshLater()
        }
    }

    func cancelFollowUpSelected() {
        Task {
            try? await store.cancelFollowUp(await selectedMessageIDs())
            advanceAndReload()
            await refreshLater()
        }
    }

    func refreshLater() async {
        if let counts = try? await store.laterCounts() {
            if counts.snoozed != snoozedCount { snoozedCount = counts.snoozed }
            if counts.followUp != followUpCount { followUpCount = counts.followUp }
        }
        if let counts = try? await store.labelCounts(), counts != labelCounts { labelCounts = counts }
    }

    /// Chaque minute : les reports arrivés à échéance reviennent, les relances apparaissent.
    func watchLater() {
        guard laterWatch == nil else { return }
        laterWatch = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if let woken = try? await self.store.wakeSnoozed(), woken > 0 {
                    self.reloadList()
                    self.showSendToast(L("later.back"))
                }
                await self.refreshLater()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }
}
