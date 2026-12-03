import AppKit
import MAiLSCore
import UniformTypeIdentifiers
import Observation

/// Le message en cours d'écriture.
@MainActor
@Observable
final class ComposeState {
    /// `nil` : la feuille est fermée.
    var draft: Draft? {
        didSet { if oldValue != draft { scheduleSave() } }
    }
    var sending = false
    var error: String?
    var signatures: [MailSignature] = []
    /// Message de fin d'envoi, affiché quelques secondes.
    var toast: String?

    @ObservationIgnored var key = ""
    @ObservationIgnored var initial = Draft()
    @ObservationIgnored var store: DraftStore?
    @ObservationIgnored private var saving: Task<Void, Never>?

    var isOpen: Bool { draft != nil }

    private func scheduleSave() {
        saving?.cancel()
        guard draft != nil else { return }
        saving = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// Garde le brouillon s'il contient quelque chose de plus que son point de départ.
    func saveNow() {
        guard let draft, let store else { return }
        if draft.isEmpty(comparedTo: initial) {
            store.delete(key)
        } else {
            do { try store.save(draft, for: key) } catch { self.error = L("compose.error.draft") }
        }
    }

    func discard() {
        saving?.cancel()
        store?.delete(key)
        draft = nil
        saving?.cancel()
    }
}

extension AppModel {
    /// Serveur d'envoi du compte ; en développement, le faux serveur local désigné par `MAILS_DEV_SMTP`.
    var smtpEndpoint: SMTPEndpoint? {
        guard let account else { return nil }
        if Bundle.main.bundleIdentifier?.hasSuffix(".dev") == true, ["127.0.0.1", "localhost"].contains(account.host) {
            return ProcessInfo.processInfo.environment["MAILS_DEV_SMTP"].flatMap { UInt16($0) }
                .map { SMTPEndpoint(host: "127.0.0.1", port: $0, security: .none) }
        }
        return SMTPEndpoint.matching(imapHost: account.host)
    }

    var canCompose: Bool { account != nil && !compose.isOpen && !showSignatures }
    var canAnswer: Bool {
        if case .ready = reader { return canCompose }
        return false
    }

    var senderAddress: String {
        guard let account else { return "" }
        return account.emailAddress.contains("127.0.0.1") ? "essai@exemple.fr" : account.emailAddress
    }

    func writeMessage(to recipients: String = "", subject: String = "", body: String = "") {
        guard canCompose else { return }
        var draft = Draft()
        draft.to = recipients
        draft.subject = subject
        draft.body = body
        // Un lien « mailto: » ouvre son propre brouillon, sans écraser le message en cours.
        open(draft, key: recipients.isEmpty && subject.isEmpty && body.isEmpty ? "new" : "mailto:\(recipients)|\(subject)")
    }

    func answer(_ kind: Draft.Kind) {
        guard canAnswer, case .ready(let message, let summary) = reader else { return }
        let author = message.headers.from.map { $0.name ?? $0.email } ?? "?"
        let date = Date(timeIntervalSince1970: TimeInterval(message.headers.sentAt ?? 0))
            .formatted(date: .abbreviated, time: .shortened)
        let header = kind == .forward
            ? L("compose.quote.forward", author, date)
            : L("compose.quote.reply", date, author)
        let draft = Draft.answering(message.headers, text: message.readingText, kind: kind, ownAddress: senderAddress, quoteHeader: header)
        open(draft, key: "\(kind):\(message.headers.messageID ?? "\(selectedFolderID ?? 0)/\(summary.uid)")")
    }

    private func open(_ fresh: Draft, key: String) {
        compose.store = DraftStore(folder: dataFolder.appendingPathComponent("Brouillons", isDirectory: true))
        compose.key = key
        compose.error = nil
        compose.toast = nil
        Task {
            compose.signatures = (try? await store.signatures()) ?? []
            var start = fresh
            start.signatureID = (compose.signatures.first(where: \.isDefault) ?? compose.signatures.first)?.id
            compose.initial = start
            compose.draft = compose.store?.load(key) ?? start
        }
    }

    func closeCompose() {
        guard !compose.sending else { return }
        compose.saveNow()
        compose.draft = nil
    }

    func attachFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return }
        var total = compose.draft?.attachments.reduce(0) { $0 + $1.data.count } ?? 0
        for url in panel.urls {
            guard let data = try? Data(contentsOf: url) else {
                compose.error = L("compose.error.file", url.lastPathComponent)
                continue
            }
            total += data.count
            // Au-delà de 20 Mo, la plupart des serveurs refusent le message.
            guard total <= 20_000_000 else {
                compose.error = L("compose.error.tooBig")
                return
            }
            let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            compose.draft?.attachments.append(OutgoingAttachment(filename: url.lastPathComponent, mimeType: type, data: data))
        }
    }

    private func rendered(_ id: Int64?) -> RenderedSignature? {
        guard let id, let signature = compose.signatures.first(where: { $0.id == id }) else { return nil }
        let folder = dataFolder.appendingPathComponent("Signatures", isDirectory: true)
        func read(_ name: String?) -> Data? { name.flatMap { try? Data(contentsOf: folder.appendingPathComponent($0)) } }
        let content = signature.content
        return SignatureRenderer.render(content, assets: .init(photo: read(content.photoFile), logo: read(content.logoFile)))
    }

    func send() {
        guard !compose.sending, let draft = compose.draft, let account else { return }
        let to = Draft.addresses(draft.to), cc = Draft.addresses(draft.cc)
        if let wrong = (to.invalid + cc.invalid).first {
            compose.error = L("compose.error.address", wrong)
            return
        }
        guard !to.valid.isEmpty || !cc.valid.isEmpty else {
            compose.error = L("compose.error.noRecipient")
            return
        }
        guard let smtp = smtpEndpoint else {
            compose.error = L("compose.error.noServer")
            return
        }
        guard let password = try? secrets.password(for: account.secretKey) else {
            compose.error = L("compose.error.password")
            return
        }
        let signature = rendered(draft.signatureID)
        let name = compose.signatures.first { $0.id == draft.signatureID }?.content.profile.name
        let message = draft.message(from: MailAddress(name: name?.isEmpty == false ? name : nil, email: senderAddress), signature: signature)
        let sentPath = folders.first { $0.role == "sent" }?.path
        compose.sending = true
        compose.error = nil
        compose.saveNow()
        // L'envoi continue même si la fenêtre se ferme.
        Task {
            defer { compose.sending = false }
            do {
                let outcome = try await MailSender.send(message, account: account, password: password, smtp: smtp, sentPath: sentPath)
                compose.discard()
                showSendToast(outcome == .sent ? L("compose.sent") : L("compose.sentNoCopy"))
                refresh()
            } catch let error as SMTPError {
                compose.error = describe(error)
            } catch {
                compose.error = error.localizedDescription
            }
        }
    }

    private func showSendToast(_ text: String) {
        compose.toast = text
        Task {
            try? await Task.sleep(for: .seconds(6))
            if compose.toast == text { compose.toast = nil }
        }
    }

    private func describe(_ error: SMTPError) -> String {
        switch error {
        case .authenticationFailed: L("compose.error.auth")
        case .rejected(let reply): L("compose.error.rejected", reply)
        case .uncertain: L("compose.error.uncertain")
        case .noRecipient: L("compose.error.noRecipient")
        case .plaintextRefused, .startTLSUnavailable: L("compose.error.tls")
        case .connection(let detail): L("compose.error.connection", detail)
        }
    }
}
