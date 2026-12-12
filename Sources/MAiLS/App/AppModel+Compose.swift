import AppKit
import MAiLSCore
import UniformTypeIdentifiers
import Observation

enum PreviewLayout: String, CaseIterable { case write, preview, split }

/// Le message en cours d'écriture.
@MainActor
@Observable
final class ComposeState {
    /// `nil` : la feuille est fermée.
    var draft: Draft? {
        didSet { if oldValue != draft { scheduleSave() } }
    }
    var outbox: [OutboxItem] = []
    var outboxShown = false
    var outboxSelection: UUID?
    /// Heure courante, avancée tant qu'un message attend : le compte à rebours en dépend.
    var now = Date()
    /// Délai pour annuler un envoi, en secondes (0 : aucun).
    var delay = UserDefaults.standard.object(forKey: "sendDelay") as? Int ?? 10 {
        didSet { UserDefaults.standard.set(delay, forKey: "sendDelay") }
    }
    var remindAttachment = UserDefaults.standard.object(forKey: "remindAttachment") as? Bool ?? true {
        didSet { UserDefaults.standard.set(remindAttachment, forKey: "remindAttachment") }
    }
    /// Envoi suspendu à la question « pièce jointe oubliée ? » ; la valeur garde l'heure demandée.
    var askingAttachment: Date??
    @ObservationIgnored var ticker: Task<Void, Never>?
    var error: String?
    var signatures: [MailSignature] = []
    /// Message de fin d'envoi, affiché quelques secondes.
    var toast: String?
    /// Une liste de suggestions ou la barre de recherche est ouverte : « esc » la ferme sans fermer le panneau.
    var suggesting = false
    /// Barre « Chercher » du panneau d'écriture : ouverte, et avec le champ « Remplacer » ou non.
    var findOpen = false
    var findWithReplace = false
    /// Avancé à chaque ⌘F / ⌥⌘F : le champ de recherche reprend le focus.
    var findTick = 0
    /// Passage à citer dès que le panneau d'écriture est prêt (« Citer et répondre » sans réponse ouverte).
    var pendingExcerpt: String?
    /// Mise en forme sous le curseur et commandes de l'éditeur.
    let format = FormatState()
    /// Écrire, voir le message comme le recevra le destinataire, ou les deux côte à côte (maquette `apercu_destinataire.html`).
    var previewLayout: PreviewLayout = .write
    /// Le logiciel et l'apparence simulés sont retenus d'une fois sur l'autre.
    var previewClient = PreviewClient(rawValue: UserDefaults.standard.string(forKey: "previewClient") ?? "") ?? .apple {
        didSet { UserDefaults.standard.set(previewClient.rawValue, forKey: "previewClient") }
    }
    var previewAppearance = PreviewAppearance(rawValue: UserDefaults.standard.string(forKey: "previewAppearance") ?? "") ?? .light {
        didSet { UserDefaults.standard.set(previewAppearance.rawValue, forKey: "previewAppearance") }
    }

    func openFind(replace: Bool) {
        findWithReplace = replace || (findOpen && findWithReplace)
        findOpen = true
        findTick += 1
    }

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
    /// Serveur d'envoi d'un compte ; en développement, le faux serveur local désigné par `MAILS_DEV_SMTP`.
    func smtpEndpoint(for account: AccountConfig) -> SMTPEndpoint? {
        if Bundle.main.bundleIdentifier?.hasSuffix(".dev") == true, ["127.0.0.1", "localhost"].contains(account.host) {
            return ProcessInfo.processInfo.environment["MAILS_DEV_SMTP"].flatMap { UInt16($0) }
                .map { SMTPEndpoint(host: "127.0.0.1", port: $0, security: .none) }
        }
        return account.smtp ?? SMTPEndpoint.matching(imapHost: account.host)
    }

    var canCompose: Bool { !accounts.isEmpty && !compose.isOpen && !showSignatures }
    var canAnswer: Bool {
        if case .ready = reader { return canCompose }
        return false
    }

    /// Compte d'envoi du message en cours d'écriture.
    var composeAccount: AccountConfig? { accounts.first { $0.secretKey == compose.draft?.accountKey } ?? account }

    /// Un lien « mailto: » ouvre un message prêt à relire dans le panneau d'écriture. Un brouillon déjà ouvert est
    /// enregistré sur ce Mac et revient au prochain « Écrire ». La fiche à copier ne sert que sans serveur d’envoi.
    func receive(_ link: Mailto, url: URL) {
        guard started, !accounts.isEmpty else { pendingMailto = (link, url); return }
        if showSignatures { closeSignatures() }
        if compose.isOpen { closeCompose() }
        let sender = account ?? accounts.first
        if let sender, smtpEndpoint(for: sender) != nil {
            writeMessage(to: (link.to + link.cc).joined(separator: ", "), subject: link.subject, body: link.body)
        } else {
            mailto = (link, url)
        }
    }

    func writeMessage(to recipients: String = "", subject: String = "", body: String = "", signature: Int64? = nil) {
        guard canCompose else { return }
        var draft = Draft()
        draft.to = recipients
        draft.subject = subject
        draft.body = body
        // Un lien « mailto: » ouvre son propre brouillon, sans écraser le message en cours.
        draft.accountKey = account?.secretKey
        open(draft, key: recipients.isEmpty && subject.isEmpty && body.isEmpty ? "new" : "mailto:\(recipients)|\(subject)", signature: signature)
    }

    func answer(_ kind: Draft.Kind) {
        guard canAnswer, case .ready(let message, let summary) = reader else { return }
        let author = message.headers.from.map { $0.name ?? $0.email } ?? "?"
        let date = Date(timeIntervalSince1970: TimeInterval(message.headers.sentAt ?? summary.sentAt))
            .formatted(date: .abbreviated, time: .shortened)
        let header = kind == .forward
            ? L("compose.quote.forward", author, date)
            : L("compose.quote.reply", date, author)
        // Réponse : le message cité reste à part, en carte (ou source des extraits) ; le transfert garde le texte repris.
        let style = ComposeDefaults.quoteStyle
        let quote = kind == .forward ? nil : QuotedMessage(
            header: header, author: author, date: date, text: message.readingText,
            originalHTML: message.hasHTML ? message.originalHTML : nil, included: style != .excerpts)
        var draft = Draft.answering(message.headers, text: message.readingText, kind: kind, ownAddress: account?.emailAddress ?? "",
                                    quoteHeader: header, quote: quote)
        draft.accountKey = account?.secretKey
        open(draft, key: "\(kind):\(message.headers.messageID ?? "\(messageFolderID ?? 0)/\(summary.uid)")")
    }

    /// « Citer et répondre » (maquette `citation.html`, C) : le passage va dans la réponse ouverte, ou en ouvre une.
    func quoteExcerpt(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if compose.draft != nil, let editor = compose.format.editor {
            editor.insertExcerpt(clean, attribution: excerptAttribution)
        } else {
            compose.pendingExcerpt = clean
            answer(.reply)
        }
    }

    /// « Léa, 7 déc. 2026 à 17:40 », au-dessus du premier extrait.
    var excerptAttribution: String? {
        if let quote = compose.draft?.quote { return L("compose.excerpt.by", quote.author, quote.date) }
        guard case .ready(let message, let summary) = reader else { return nil }
        let author = message.headers.from.map { $0.name ?? $0.email } ?? "?"
        let date = Date(timeIntervalSince1970: TimeInterval(message.headers.sentAt ?? summary.sentAt)).formatted(date: .abbreviated, time: .shortened)
        return L("compose.excerpt.by", author, date)
    }

    private func open(_ fresh: Draft, key: String, signature: Int64? = nil) {
        prepare(key: key)
        Task {
            compose.signatures = (try? await store.signatures()) ?? []
            var start = fresh
            start.signatureID = signature ?? (compose.signatures.first(where: \.isDefault) ?? compose.signatures.first)?.id
            compose.initial = start
            compose.draft = compose.store?.load(key) ?? start
        }
    }

    /// Rouvre un message repris de la boîte d'envoi, tel quel.
    func resume(_ draft: Draft, key: String) {
        prepare(key: key)
        Task {
            compose.signatures = (try? await store.signatures()) ?? []
            compose.initial = Draft()
            compose.draft = draft
        }
    }

    private func prepare(key: String) {
        ContactDirectory.shared.refresh(store: store)
        compose.suggesting = false
        compose.findOpen = false
        compose.store = DraftStore(folder: dataFolder.appendingPathComponent("Brouillons", isDirectory: true))
        compose.key = key
        compose.error = nil
        compose.toast = nil
        compose.askingAttachment = nil
    }

    /// « Brouillon » (⌘S) : le message part dans le dossier Brouillons du compte, sur le serveur, et le panneau se ferme.
    /// La copie gardée sur ce Mac n'est effacée qu'une fois le serveur d'accord : une panne ne fait rien perdre.
    func saveDraftToServer() {
        guard var draft = compose.draft else { return }
        guard let sender = composeAccount, let accountID = sender.id,
              let path = foldersByAccount[accountID]?.first(where: { $0.role == "drafts" })?.path else {
            compose.error = L("compose.draft.noFolder")
            return
        }
        guard let password = try? secrets.password(for: sender.secretKey) else {
            compose.error = L("compose.error.password")
            return
        }
        // Sans la signature : elle s'ajoute à l'envoi, et reprendre le brouillon ne la double pas.
        let name = compose.signatures.first { $0.id == draft.signatureID }?.content.profile.name
        let message = draft.message(from: MailAddress(name: name?.isEmpty == false ? name : nil, email: sender.emailAddress), signature: nil,
                                    writtenHTML: RichConvert.writtenHTML(for: draft))
        let previous = draft.serverMessageID
        draft.serverMessageID = message.messageID
        compose.draft = draft
        compose.saveNow()
        let key = compose.key, local = compose.store
        compose.draft = nil
        Task {
            do {
                try await DraftUploader.save(message, account: sender, password: password, path: path, replacing: previous)
                local?.delete(key)
                showSendToast(L("compose.draft.saved"))
                refresh()
            } catch {
                showSendToast(L("compose.draft.failed"))
            }
        }
    }

    /// Le message est parti : sa version rangée dans Brouillons n'a plus lieu d'être.
    func removeServerDraft(_ messageID: String, account: AccountConfig) {
        guard let accountID = account.id, let path = foldersByAccount[accountID]?.first(where: { $0.role == "drafts" })?.path,
              let password = try? secrets.password(for: account.secretKey) else { return }
        Task {
            try? await DraftUploader.remove(messageID, account: account, password: password, path: path)
            refresh()
        }
    }

    var isDraftOpen: Bool {
        guard !showSignatures, case .ready = reader, let folderID = messageFolderID else { return false }
        return folderAnywhere(folderID)?.role == "drafts"
    }

    /// « Continuer la rédaction » : le brouillon du serveur revient dans le panneau d'écriture.
    func continueDraft() {
        guard isDraftOpen, case .ready(let message, _) = reader else { return }
        func list(_ addresses: [MailAddress]) -> String {
            addresses.map { ContactCandidate(name: $0.name, email: $0.email, source: .exchanged).formatted }.joined(separator: ", ")
        }
        var draft = Draft()
        draft.to = list(message.headers.to)
        draft.cc = list(message.headers.cc)
        draft.subject = message.headers.subject
        draft.body = message.readingText
        draft.inReplyTo = message.headers.inReplyTo
        draft.references = message.headers.references
        draft.serverMessageID = message.headers.messageID
        draft.accountKey = account?.secretKey
        let key = "draft:\(message.headers.messageID ?? UUID().uuidString)"
        // Les pièces jointes reviennent aussi : le message est relu en entier (souvent déjà sur ce Mac).
        guard !message.attachments.isEmpty, let folderID = messageFolderID, let uid = selectedUID else {
            open(draft, key: key)
            return
        }
        Task {
            if let raw = try? await raw(folderID: folderID, uid: uid) {
                draft.attachments = await Task.detached(priority: .userInitiated) { Draft.resumedAttachments(from: raw) }.value
            } else {
                showSendToast(L("att.error"))
            }
            open(draft, key: key)
        }
    }

    func closeCompose() {
        compose.saveNow()
        compose.draft = nil
    }

    func attachFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return }
        attach(panel.urls)
    }

    /// Fichiers choisis ou déposés sur le panneau d'écriture ; les dossiers sont ignorés.
    func attach(_ urls: [URL]) {
        var total = compose.draft?.attachments.reduce(0) { $0 + $1.data.count } ?? 0
        for url in urls where !url.hasDirectoryPath {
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

    func rendered(_ id: Int64?) -> RenderedSignature? {
        guard let id, let signature = compose.signatures.first(where: { $0.id == id }) else { return nil }
        let folder = dataFolder.appendingPathComponent("Signatures", isDirectory: true)
        func read(_ name: String?) -> Data? { name.flatMap { try? Data(contentsOf: folder.appendingPathComponent($0)) } }
        let content = signature.content
        return SignatureRenderer.render(content, assets: .init(photo: read(content.photoFile), logo: read(content.logoFile)))
    }

    /// Le message tel qu'il partirait maintenant (même fabrication que l'envoi), pour l'aperçu. Rien n'est envoyé ni enregistré.
    func previewMessage() -> OutgoingMessage? {
        guard let draft = compose.draft else { return nil }
        let sender = composeAccount?.emailAddress ?? ""
        let name = compose.signatures.first { $0.id == draft.signatureID }?.content.profile.name
        return draft.message(from: MailAddress(name: name?.isEmpty == false ? name : nil, email: sender), signature: rendered(draft.signatureID),
                             writtenHTML: RichConvert.writtenHTML(for: draft))
    }

    // MARK: Images dans le texte (maquette `apercu_destinataire.html`)

    /// Met dans le texte une image déjà jointe : elle quitte la liste des pièces jointes et part avec le texte (`cid:`).
    func insertInText(attachmentAt index: Int) {
        guard let draft = compose.draft, draft.attachments.indices.contains(index) else { return }
        let file = draft.attachments[index]
        guard file.contentID == nil, file.mimeType.hasPrefix("image/") else { return }
        guard var ready = RichImages.webSafe(file) else {
            compose.error = L("compose.error.file", file.filename)
            return
        }
        let id = "img-\(UUID().uuidString.lowercased())@mails"
        ready.contentID = id
        guard let picture = NSImage(data: ready.data) else { return }
        RichImages.cache[id] = picture
        compose.draft?.attachments[index] = ready
        let info = RichImage(id: id, name: ready.filename, width: 50)
        Task {
            // En aperçu seul, l'éditeur n'existe pas : on revient d'abord à l'écriture.
            if compose.previewLayout == .preview {
                compose.previewLayout = .write
                try? await Task.sleep(for: .milliseconds(150))
            }
            compose.format.editor?.insertInlineImage(info)
        }
    }

    /// « Insérer une image… » : choisit des images et les met directement dans le texte.
    func insertImagesFromFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK else { return }
        let before = compose.draft?.attachments.count ?? 0
        attach(panel.urls)
        // `attach` est asynchrone pour les gros fichiers : on place chaque image dès qu'elle est jointe.
        Task {
            try? await Task.sleep(for: .milliseconds(120))
            guard let count = compose.draft?.attachments.count, count > before else { return }
            for index in before..<count { insertInText(attachmentAt: index) }
        }
    }

    /// L'image quitte le texte : elle redevient une pièce jointe ordinaire.
    func detachInlineImage(_ id: String) {
        guard let index = compose.draft?.attachments.firstIndex(where: { $0.contentID == id }) else { return }
        compose.draft?.attachments[index].contentID = nil
    }

    func openInlineImage(_ id: String) {
        guard let file = compose.draft?.attachments.first(where: { $0.contentID == id }) else { return }
        previewOutgoing(file)
    }

    /// ⇧⌘P : bascule entre écrire et voir l'aperçu.
    func togglePreview() {
        compose.previewLayout = compose.previewLayout == .write ? .preview : .write
    }

    /// `date` : « Envoyer plus tard ». Le message passe toujours par la boîte d'envoi.
    func send(at date: Date? = nil, ignoringReminder: Bool = false) {
        guard let draft = compose.draft else { return }
        let to = Draft.addresses(draft.to), cc = Draft.addresses(draft.cc), bcc = Draft.addresses(draft.bcc ?? "")
        if let wrong = (to.invalid + cc.invalid + bcc.invalid).first {
            compose.error = L("compose.error.address", wrong)
            return
        }
        guard !to.valid.isEmpty || !cc.valid.isEmpty || !bcc.valid.isEmpty else {
            compose.error = L("compose.error.noRecipient")
            return
        }
        guard let sender = composeAccount, smtpEndpoint(for: sender) != nil else {
            compose.error = L("compose.error.noServer")
            return
        }
        if !ignoringReminder, compose.remindAttachment, AttachmentReminder.seemsMissing(draft) {
            compose.askingAttachment = .some(date)
            return
        }
        let signature = rendered(draft.signatureID)
        let name = compose.signatures.first { $0.id == draft.signatureID }?.content.profile.name
        let message = draft.message(from: MailAddress(name: name?.isEmpty == false ? name : nil, email: sender.emailAddress), signature: signature,
                                    writtenHTML: RichConvert.writtenHTML(for: draft))
        enqueue(draft, message: message, at: date)
    }

    func showSendToast(_ text: String) {
        compose.toast = text
        Task {
            try? await Task.sleep(for: .seconds(6))
            if compose.toast == text { compose.toast = nil }
        }
    }

    func describe(_ error: SMTPError) -> String {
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
