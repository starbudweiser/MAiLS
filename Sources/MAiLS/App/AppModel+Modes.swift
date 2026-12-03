import Foundation
import MAiLSCore

/// Flux, Personnes et Tableau : d'autres façons de regarder le même courrier. Les actions sont celles de la liste.
extension AppModel {
    var inMode: Bool { modes.current != .list }

    func setMode(_ mode: ViewMode) {
        guard modes.choices.contains(mode), mode != modes.current, !showSignatures, !compose.isOpen else { return }
        modes.toast = nil
        modes.openedCard = nil
        modes.fluxReply = nil
        clearSelection()
        modes.current = mode
        guard mode != .list else {
            modes.explaining = nil
            return returnToList()
        }
        // Un champ de la liste garderait sinon le clavier.
        releaseKeyboard()
        modes.explaining = modes.firstVisit(mode) ? mode : nil
        Task { await reloadMode() }
    }

    /// Désactiver le mode ouvert ramène à la liste.
    func setModeEnabled(_ mode: ViewMode, _ on: Bool) {
        modes.setEnabled(mode, on)
        if !on, modes.current == mode { leaveMode() }
    }

    func leaveMode() {
        guard inMode else { return }
        modes.current = .list
        modes.explaining = nil
        modes.toast = nil
        clearSelection()
        returnToList()
    }

    // MARK: Données

    private func folderIDs(_ roles: [FolderRole]) -> [Int64] {
        accounts.flatMap { config -> [Int64] in
            let all = config.id.flatMap { foldersByAccount[$0] } ?? []
            return all.filter { folder in roles.contains { $0.rawValue == folder.role } }.map(\.id)
        }
    }

    private var ownAddresses: Set<String> { Set(accounts.map { $0.emailAddress.lowercased() }) }

    func folderAnywhere(_ id: Int64) -> FolderSummary? { foldersByAccount.values.lazy.flatMap { $0 }.first { $0.id == id } }

    func reloadMode() async {
        switch modes.current {
        case .list: return
        case .flux: await reloadFlux()
        case .people: await reloadPeople()
        case .board: await reloadBoard()
        }
    }

    private func reloadFlux() async {
        guard let fresh = try? await store.fluxQueue(inboxIDs: folderIDs([.inbox])) else { return }
        var queue = fresh.filter { !modes.skipped.contains($0.id) }
        // La carte à l'écran ne change pas sous les yeux quand un nouveau message arrive.
        if let head = modes.queue.first, let i = queue.firstIndex(where: { $0.id == head.id }), i > 0 {
            queue.insert(queue.remove(at: i), at: 0)
        }
        modes.queue = queue
        openFluxHead()
    }

    private func openFluxHead() {
        guard modes.current == .flux else { return }
        guard let head = modes.queue.first else { return clearSelection() }
        open(head.summary)
    }

    private func reloadPeople() async {
        guard var people = try? await store.people(folderIDs: folderIDs([.inbox, .sent, .archive]), own: ownAddresses) else { return }
        // Entre le départ d'un message et son arrivée dans Archive, la personne choisie peut manquer un instant :
        // elle reste à sa place au lieu de céder la sélection à une autre.
        if let current = modes.person, !people.persons.contains(where: { $0.email == current }),
           let i = modes.people.persons.firstIndex(where: { $0.email == current }) {
            people.persons.insert(modes.people.persons[i], at: min(i, people.persons.count))
        }
        modes.people = people
        let known = modes.person == ModesState.others ? !people.others.isEmpty : people.persons.contains { $0.email == modes.person }
        if !known { modes.person = people.persons.first?.email }
        await reloadExchange()
    }

    private func reloadExchange() async {
        guard let person = modes.person, person != ModesState.others else {
            modes.exchange = []
            return
        }
        let messages = (try? await store.exchange(with: person, folderIDs: folderIDs([.inbox, .sent, .archive]))) ?? []
        guard modes.person == person else { return }
        modes.exchange = messages
        modes.viewed.insert(person)
    }

    func selectPerson(_ email: String) {
        guard email != modes.person else { return }
        modes.person = email
        modes.personReply = ""
        modes.exchange = []
        Task { await reloadExchange() }
    }

    /// ↑ et ↓ dans la liste des personnes.
    func movePerson(_ delta: Int) {
        let shown = shownPeople
        guard !shown.isEmpty else { return }
        let i = shown.firstIndex { $0.email == modes.person } ?? (delta > 0 ? -1 : shown.count)
        selectPerson(shown[min(max(i + delta, 0), shown.count - 1)].email)
    }

    var shownPeople: [Correspondent] {
        let query = modes.personSearch.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return modes.people.persons }
        return modes.people.persons.filter { CommandSearch.matches($0.displayName + " " + $0.email, query: query) }
    }

    private func reloadBoard() async {
        guard let cards = try? await store.board(folderIDs: folderIDs([.inbox, .sent, .archive]), own: ownAddresses) else { return }
        modes.cards = cards
    }

    /// Le texte d'un message, sans les reprises. Lecture seule : il reste non lu.
    func loadModeText(_ message: ModeMessage) async {
        let key = message.id
        guard modes.texts[key] == nil, !modes.loading.contains(key), let folder = folderAnywhere(message.folderID),
              let session = accountID(ofFolder: message.folderID).flatMap({ sessions[$0] }) else { return }
        modes.loading.insert(key)
        defer { modes.loading.remove(key) }
        guard let bytes = try? await session.messageBytes(
            folderID: folder.id, folderPath: folder.path, uidValidity: folder.uidValidity ?? 0, uid: message.uid) else { return }
        modes.texts[key] = await Task.detached(priority: .utility) {
            let readable = ReadableMessage.make(from: bytes)
            return ModeText(text: ModeRules.withoutQuotes(String(readable.readingText.prefix(20_000))),
                            files: readable.attachments.map(\.filename))
        }.value
    }

    /// Ouvre le message dans la liste classique.
    func showInList(_ message: ModeMessage) {
        Task { await showMessage(folderID: message.folderID, uid: message.uid) }
    }

    // MARK: Actions communes

    private func target(role: String, for message: ModeMessage) -> (session: AccountSession, path: String)? {
        guard let owner = accountID(ofFolder: message.folderID), let session = sessions[owner],
              let folder = foldersByAccount[owner]?.first(where: { $0.role == role }), folder.id != message.folderID else { return nil }
        return (session, folder.path)
    }

    private var tomorrow: Date {
        snoozeChoices.first { $0.preset == .tomorrow }?.date ?? Date().addingTimeInterval(86_400)
    }

    // MARK: Flux

    private func advanceFlux(_ step: FluxStep) {
        modes.history.append(step)
        if let pile = step.pile { modes.piles[pile, default: 0] += 1 }
        modes.queue.removeAll { $0.id == step.message.id }
        modes.fluxReply = nil
        clearSelection()
        openFluxHead()
    }

    /// Archiver (`archive`) ou corbeille (`trash`), annulable pendant quelques secondes.
    func fluxMove(role: String) {
        guard let message = modes.queue.first else { return }
        guard let target = target(role: role, for: message) else { return modes.show(L("mode.noFolder")) }
        let pile: FluxPile = role == "trash" ? .trashed : .archived
        advanceFlux(FluxStep(pile: pile, message: message))
        modes.show(L("flux.toast.\(pile.rawValue)", subjectText(message.subject)), undo: true)
        Task {
            let ids = (try? await target.session.perform(.move(to: target.path), folderID: message.folderID, uids: [message.uid],
                                                        delay: Self.undoDelay)) ?? []
            if let i = modes.history.lastIndex(where: { $0.message.id == message.id }) { modes.history[i].moveIDs = ids }
        }
    }

    func fluxSnooze() {
        guard let message = modes.queue.first else { return }
        guard let id = message.messageID else { return modes.show(L("later.noID")) }
        Task {
            do { try await store.snooze([id], until: tomorrow) } catch { return modes.show(L("later.failed")) }
            advanceFlux(FluxStep(pile: .snoozed, message: message, snoozed: id))
            modes.show(L("flux.toast.snoozed", subjectText(message.subject)), undo: true)
            await refreshLater()
        }
    }

    func fluxSkip() {
        guard let message = modes.queue.first else { return }
        modes.skipped.insert(message.id)
        advanceFlux(FluxStep(pile: nil, message: message))
    }

    /// Choisir un message dans « Ensuite » : il passe en tête.
    func fluxPick(_ id: String) {
        guard let i = modes.queue.firstIndex(where: { $0.id == id }), i > 0 else { return }
        modes.queue.insert(modes.queue.remove(at: i), at: 0)
        modes.fluxReply = nil
        openFluxHead()
    }

    func fluxStartReply() {
        // Le champ s'ouvre même pendant le chargement : sans lui, la suite de la saisie agirait comme des raccourcis.
        guard !modes.queue.isEmpty else { return }
        modes.fluxReply = ""
    }

    func fluxSendReply() {
        guard let message = modes.queue.first, case .ready(let readable, _) = reader, let text = modes.fluxReply else { return }
        Task {
            guard await quickReply(to: message, headers: readable.headers, original: readable.readingText, text: text) else { return }
            if let session = accountID(ofFolder: message.folderID).flatMap({ sessions[$0] }) {
                _ = try? await session.perform(.seen(true), folderID: message.folderID, uids: [message.uid])
            }
            // Un envoi s'annule par son propre bandeau : « Annuler » du Flux ne le défait pas.
            advanceFlux(FluxStep(pile: .replied, message: message))
            modes.history.removeLast()
        }
    }

    func fluxUndo() {
        guard let step = modes.history.popLast() else { return }
        modes.toast = nil
        Task {
            if !step.moveIDs.isEmpty {
                let session = accountID(ofFolder: step.message.folderID).flatMap { sessions[$0] }
                // Trop tard : le message est déjà parti.
                guard let session, let count = try? await session.undo(step.moveIDs), count > 0 else { return modes.show(L("mode.tooLate")) }
            }
            if let id = step.snoozed {
                try? await store.unsnooze([id])
                await refreshLater()
            }
            modes.skipped.remove(step.message.id)
            if let pile = step.pile { modes.piles[pile, default: 1] -= 1 }
            modes.queue.removeAll { $0.id == step.message.id }
            modes.queue.insert(step.message, at: 0)
            openFluxHead()
        }
    }

    func subjectText(_ subject: String) -> String { subject.isEmpty ? L("list.noSubject") : subject }

    // MARK: Réponse rapide

    /// Réponse écrite dans un mode : même boîte d'envoi et même délai d'annulation que le panneau d'écriture.
    private func quickReply(to message: ModeMessage, headers: ParsedHeaders, original: String, text: String) async -> Bool {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return false }
        guard let owner = accountID(ofFolder: message.folderID), let account = accounts.first(where: { $0.id == owner }),
              smtpEndpoint(for: account) != nil else {
            modes.show(L("compose.error.noServer"))
            return false
        }
        let author = headers.from.map { $0.name ?? $0.email } ?? "?"
        let date = Date(timeIntervalSince1970: TimeInterval(headers.sentAt ?? message.sentAt))
            .formatted(date: .abbreviated, time: .shortened)
        var draft = Draft.answering(headers, text: original, kind: .reply, ownAddress: account.emailAddress,
                                    quoteHeader: L("compose.quote.reply", date, author))
        draft.body = body + draft.body
        draft.accountKey = account.secretKey
        guard !Draft.addresses(draft.to).valid.isEmpty else {
            modes.show(L("compose.error.noRecipient"))
            return false
        }
        compose.signatures = (try? await store.signatures()) ?? []
        draft.signatureID = (compose.signatures.first(where: \.isDefault) ?? compose.signatures.first)?.id
        let name = compose.signatures.first { $0.id == draft.signatureID }?.content.profile.name
        let outgoing = draft.message(from: MailAddress(name: name?.isEmpty == false ? name : nil, email: account.emailAddress),
                                     signature: rendered(draft.signatureID))
        guard enqueueReply(draft, message: outgoing, account: account) else {
            modes.show(L("outbox.error.save"))
            return false
        }
        return true
    }

    // MARK: Personnes

    func sendPersonReply() {
        let text = modes.personReply
        // On répond au dernier message reçu de cette personne.
        guard let message = modes.exchange.last(where: { $0.role != "sent" && $0.fromEmail?.lowercased() == modes.person }) else {
            return modes.show(L("people.nothingToAnswer"))
        }
        guard let folder = folderAnywhere(message.folderID),
              let session = accountID(ofFolder: message.folderID).flatMap({ sessions[$0] }) else { return }
        Task {
            guard let bytes = try? await session.messageBytes(
                folderID: folder.id, folderPath: folder.path, uidValidity: folder.uidValidity ?? 0, uid: message.uid)
            else { return modes.show(L("err.offline")) }
            let readable = await Task.detached(priority: .userInitiated) { ReadableMessage.make(from: bytes) }.value
            if await quickReply(to: message, headers: readable.headers, original: readable.readingText, text: text), modes.personReply == text {
                modes.personReply = ""
            }
        }
    }

    /// Les messages reçus de la personne qui sont encore dans une Réception.
    private var personInbox: [ModeMessage] { modes.exchange.filter { $0.role == "inbox" } }

    func snoozePerson() {
        let ids = personInbox.compactMap(\.messageID)
        guard !ids.isEmpty else { return modes.show(L("people.nothingInInbox")) }
        Task {
            do { try await store.snooze(ids, until: tomorrow) } catch { return modes.show(L("later.failed")) }
            modes.show(L("later.snoozed", tomorrow.formatted(date: .abbreviated, time: .shortened)))
            await refreshLater()
            await reloadMode()
        }
    }

    func archivePerson() {
        let messages = personInbox
        guard !messages.isEmpty else { return modes.show(L("people.nothingInInbox")) }
        Task {
            var moved = 0
            for (folderID, group) in Dictionary(grouping: messages, by: \.folderID) {
                guard let first = group.first, let target = target(role: "archive", for: first) else { continue }
                let ids = (try? await target.session.perform(.move(to: target.path), folderID: folderID, uids: group.map(\.uid))) ?? []
                if !ids.isEmpty { moved += group.count }
            }
            modes.show(moved > 0 ? L("people.archived", moved) : L("mode.noFolder"))
            await reloadMode()
        }
    }

    // MARK: Tableau

    var openedCard: BoardCard? { modes.cards.first { $0.id == modes.openedCard } }

    func openCard(_ id: String) {
        guard let card = modes.cards.first(where: { $0.id == id }) else { return }
        modes.openedCard = id
        open(card.message.summary)
    }

    func closeCard() {
        modes.openedCard = nil
        clearSelection()
    }

    func moveCard(_ id: String, to lane: BoardLane) {
        guard let i = modes.cards.firstIndex(where: { $0.id == id }), modes.cards[i].lane != lane else { return }
        guard let messageID = modes.cards[i].message.messageID else { return modes.show(L("later.noID")) }
        modes.cards[i].lane = lane
        Task {
            do { try await store.setLane(lane, messageID: messageID) } catch { return modes.show(L("later.failed")) }
            modes.show(L("board.moved", L("board.lane.\(lane.rawValue)")))
        }
    }

    func filtered(_ lane: BoardLane) -> [BoardCard] {
        let query = modes.cardFilter.trimmingCharacters(in: .whitespaces)
        return modes.cards.filter { card in
            card.lane == lane && (query.isEmpty || CommandSearch.matches(
                [card.message.fromName, card.message.fromEmail, card.message.toText, card.message.subject].compactMap { $0 }.joined(separator: " "),
                query: query))
        }
    }
}
