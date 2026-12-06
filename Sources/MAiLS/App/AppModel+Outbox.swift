import Foundation
import MAiLSCore

/// La boîte d'envoi : délai d'annulation, envois programmés, reprises. Elle vit dans le modèle, pas dans la fenêtre.
extension AppModel {
    private var outboxStore: OutboxStore { OutboxStore(folder: dataFolder.appendingPathComponent("BoiteEnvoi", isDirectory: true)) }
    private var draftStore: DraftStore { DraftStore(folder: dataFolder.appendingPathComponent("Brouillons", isDirectory: true)) }

    /// La boîte est montrée à la place du courrier.
    var showsOutbox: Bool { compose.outboxShown && !showSignatures }

    /// Message en cours de délai, le plus proche : c'est lui que le bandeau montre.
    var countingDown: OutboxItem? {
        compose.outbox.filter { !$0.scheduled && ($0.state == .waiting || $0.state == .sending) }.min { $0.sendAt < $1.sendAt }
    }

    func loadOutbox() {
        let now = Date()
        let known = Set(accounts.map(\.secretKey))
        compose.outbox = outboxStore.load().filter { known.contains($0.accountKey) }.map { item in
            let reviewed = item.reviewedAtLaunch(now: now)
            if reviewed.state != item.state { try? outboxStore.save(reviewed) }
            return reviewed
        }
        if compose.outbox.contains(where: { $0.state == .missed || $0.state == .interrupted }) { showSendToast(L("outbox.review")) }
        runOutbox()
    }

    func removeFromOutbox(accountKey: String) {
        for item in compose.outbox where item.accountKey == accountKey { try? outboxStore.delete(item.id) }
        compose.outbox.removeAll { $0.accountKey == accountKey }
        compose.outboxShown = false
    }

    /// Met le message dans la boîte. Rien n'est effacé tant qu'il n'est pas écrit sur le disque.
    func enqueue(_ draft: Draft, message: OutgoingMessage, at date: Date?) {
        guard let sender = composeAccount else { return }
        let item = OutboxItem(accountKey: sender.secretKey, draft: draft, draftKey: compose.key, message: message,
                              sendAt: date ?? Date().addingTimeInterval(TimeInterval(compose.delay)), scheduled: date != nil)
        do { try outboxStore.save(item) } catch {
            compose.error = L("outbox.error.save")
            return
        }
        compose.outbox.append(item)
        compose.now = Date()
        compose.discard()
        if let date { showSendToast(L("outbox.scheduled", date.formatted(date: .abbreviated, time: .shortened))) }
        runOutbox()
    }

    /// Réponse rapide d'un mode : comme `enqueue`, sans passer par le panneau d'écriture.
    func enqueueReply(_ draft: Draft, message: OutgoingMessage, account: AccountConfig) -> Bool {
        let item = OutboxItem(accountKey: account.secretKey, draft: draft, draftKey: "reply:\(message.messageID)", message: message,
                              sendAt: Date().addingTimeInterval(TimeInterval(compose.delay)), scheduled: false)
        do { try outboxStore.save(item) } catch { return false }
        compose.outbox.append(item)
        compose.now = Date()
        runOutbox()
        return true
    }

    private func runOutbox() {
        compose.ticker?.cancel()  // un nouvel envoi ne doit pas attendre la fin d'une longue pause
        compose.ticker = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.compose.outbox.contains(where: { $0.state == .waiting }) else { break }
                self.compose.now = Date()
                for item in self.compose.outbox {
                    switch item.action(now: self.compose.now) {
                    case .send: self.deliver(item.id)
                    case .askAgain:
                        self.update(item.id) { $0.state = .missed }
                        self.showSendToast(L("outbox.review"))
                    case .wait: break
                    }
                }
                try? await Task.sleep(for: self.outboxPause())
            }
            if !Task.isCancelled { self?.compose.ticker = nil }
        }
    }

    /// Demi-seconde seulement quand un compte à rebours est à l'écran ; sinon jusqu'à la prochaine échéance (30 s au plus,
    /// pour rattraper une mise en veille).
    private func outboxPause() -> Duration {
        let waiting = compose.outbox.filter { $0.state == .waiting }
        if showsOutbox || waiting.contains(where: { !$0.scheduled }) { return .milliseconds(500) }
        let next = waiting.map { $0.sendAt.timeIntervalSinceNow }.min() ?? 30
        return .milliseconds(Int(min(max(next, 0.5), 30) * 1000))
    }

    @discardableResult
    private func update(_ id: UUID, _ change: (inout OutboxItem) -> Void) -> Bool {
        guard let index = compose.outbox.firstIndex(where: { $0.id == id }) else { return false }
        change(&compose.outbox[index])
        do { try outboxStore.save(compose.outbox[index]); return true } catch { return false }
    }

    private func remove(_ id: UUID) {
        try? outboxStore.delete(id)
        compose.outbox.removeAll { $0.id == id }
        if compose.outboxSelection == id { compose.outboxSelection = nil }
    }

    private func deliver(_ id: UUID) {
        guard let item = compose.outbox.first(where: { $0.id == id }), item.state != .sending,
              let account = accounts.first(where: { $0.secretKey == item.accountKey }) else { return }
        func fail(_ text: String) {
            update(id) { $0.state = .failed(text) }
            Sounds.play(.error)
            showSendToast(L("outbox.failed"))
        }
        guard let smtp = smtpEndpoint(for: account) else { return fail(L("compose.error.noServer")) }
        guard let password = try? secrets.password(for: account.secretKey) else { return fail(L("compose.error.password")) }
        // Noté sur le disque AVANT de parler au serveur : après un plantage, rien ne repart tout seul.
        guard update(id, { $0.state = .sending }) else { return fail(L("outbox.error.save")) }
        var message = item.message
        message.date = Date()
        let sentPath = account.id.flatMap { foldersByAccount[$0]?.first { $0.role == "sent" }?.path }
        Task {
            do {
                let outcome = try await MailSender.send(message, account: account, password: password, smtp: smtp, sentPath: sentPath)
                remove(id)
                if let draftID = item.draft.serverMessageID { removeServerDraft(draftID, account: account) }
                Sounds.play(.send)
                showSendToast(outcome == .sent ? L("compose.sent") : L("compose.sentNoCopy"))
                refresh()
            } catch SMTPError.uncertain {
                update(id) { $0.state = .interrupted }
                showSendToast(L("outbox.failed"))
            } catch let error as SMTPError {
                fail(describe(error))
            } catch {
                fail(error.localizedDescription)
            }
        }
    }

    /// « Envoyer maintenant » : demandé par l'utilisateur, quel que soit l'état.
    func sendNow(_ id: UUID) {
        guard let item = compose.outbox.first(where: { $0.id == id }), item.state != .sending else { return }
        update(id) { $0.state = .waiting; $0.sendAt = Date() }
        deliver(id)
    }

    func deleteFromOutbox(_ id: UUID) {
        guard compose.outbox.first(where: { $0.id == id })?.state != .sending else { return }
        remove(id)
    }

    /// Annuler ou modifier : le message revient dans l'écran d'écriture.
    func reopen(_ id: UUID) {
        guard let item = compose.outbox.first(where: { $0.id == id }), item.state != .sending else { return }
        if compose.isOpen { closeCompose() }
        let drafts = draftStore
        // Un autre brouillon occupe la même place : il passe dans la boîte d'envoi, visible, plutôt que d'être écrasé.
        if let other = drafts.load(item.draftKey), other != item.draft {
            var aside = OutboxItem(accountKey: item.accountKey, draft: other, draftKey: item.draftKey,
                                   message: other.message(from: item.message.from, signature: nil), sendAt: Date(), scheduled: false)
            aside.state = .shelved
            guard (try? outboxStore.save(aside)) != nil else { return }
            compose.outbox.append(aside)
        }
        do { try drafts.save(item.draft, for: item.draftKey) } catch {
            showSendToast(L("compose.error.draft"))
            return
        }
        remove(id)
        compose.outboxShown = false
        resume(item.draft, key: item.draftKey)
    }
}
