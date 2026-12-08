import AppKit
import MAiLSCore

/// Pièces jointes : aperçu, enregistrement, boîte commune (maquette `maquettes/resume_pj.html`).
extension AppModel {
    /// Une pièce, désignée par son message.
    struct AttachmentRef: Equatable {
        let folderID: Int64
        let uid: UInt32
        let position: Int
        let name: String
    }

    func ref(_ info: AttachmentInfo) -> AttachmentRef? {
        guard let folderID = messageFolderID, let uid = selectedUID else { return nil }
        return AttachmentRef(folderID: folderID, uid: uid, position: info.position, name: info.filename)
    }

    func openAttachments() {
        selectAttachmentsBox()
        reloadAttachments()
    }

    func reloadAttachments() {
        let group = attachmentGroup
        Task {
            guard let found = try? await store.attachments(group), group == attachmentGroup else { return }
            attachmentEntries = found.entries
            attachmentTotal = found.total
        }
    }

    func raw(folderID: Int64, uid: UInt32) async throws -> [UInt8] {
        guard let owner = accountID(ofFolder: folderID), let session = sessions[owner],
              let folder = foldersByAccount[owner]?.first(where: { $0.id == folderID })
        else { throw CancellationError() }
        return try await session.messageBytes(folderID: folderID, folderPath: folder.path, uidValidity: folder.uidValidity ?? 0, uid: uid)
    }

    /// Le message n'est téléchargé qu'ici, à la demande. La liste du serveur et l'analyse du message peuvent compter
    /// différemment : à rang égal le nom doit correspondre, sinon on cherche le nom.
    private func bytes(of ref: AttachmentRef) async -> [UInt8]? {
        do {
            let message = try await raw(folderID: ref.folderID, uid: ref.uid)
            let found = await Task.detached(priority: .userInitiated) { () -> [UInt8]? in
                // Le plus souvent le rang est bon : une seule analyse du message.
                let first = MIMEParser.parse(message, extract: ref.position)
                let listed = first.attachments
                if listed.indices.contains(ref.position), listed[ref.position].filename == ref.name { return first.extracted }
                let position = listed.first { $0.position == ref.position && $0.filename == ref.name }?.position
                    ?? listed.first { $0.filename == ref.name }?.position
                    ?? (listed.indices.contains(ref.position) ? ref.position : nil)
                return position.flatMap { MIMEParser.parse(message, extract: $0).extracted }
            }.value
            if found == nil { showSendToast(L("att.error")) }
            return found
        } catch {
            showSendToast(L("att.error"))
            return nil
        }
    }

    // MARK: Aperçus sous le message

    static func thumbKey(folderID: Int64, uid: UInt32) -> String { "\(folderID)-\(uid)" }

    /// Rend en dernière priorité les pièces affichables du message ouvert (20 Mo au plus chacune), toutes d'un coup :
    /// la vue web ne se recharge qu'une fois. Silencieux en cas d'échec : la pastille reste.
    func loadThumbnails(folderID: Int64, uid: UInt32, attachments: [AttachmentInfo]) async {
        let key = Self.thumbKey(folderID: folderID, uid: uid)
        guard AttachmentPrefs.shared.style != .none, attachmentThumbs[key] == nil else { return }
        let wanted = attachments.filter {
            let kind = AttachmentKind(filename: $0.filename)
            return kind.previewable && !kind.canRunCode && $0.size <= AttachmentKind.previewLimit
        }
        guard !wanted.isEmpty, let message = try? await raw(folderID: folderID, uid: uid) else { return }
        var found: [Int: AttachmentThumb] = [:]
        for item in wanted {
            if Task.isCancelled { return }
            let data = await Task.detached(priority: .utility) { () -> [UInt8]? in
                let parsed = MIMEParser.parse(message, extract: item.position)
                guard parsed.attachments.indices.contains(item.position), parsed.attachments[item.position].filename == item.filename else {
                    let position = parsed.attachments.first { $0.filename == item.filename }?.position
                    return position.flatMap { MIMEParser.parse(message, extract: $0).extracted }
                }
                return parsed.extracted
            }.value
            guard let data, data.count <= AttachmentKind.previewLimit,
                  let thumb = await Thumbnailer.make(Data(data), filename: item.filename) else { continue }
            found[item.position] = thumb
        }
        if attachmentThumbs.count > 40 { attachmentThumbs.removeAll() }  // mémoire tenue : quelques messages récents
        attachmentThumbs[key] = found
    }

    static func composeThumbKey(_ file: OutgoingAttachment) -> String { "\(file.filename)-\(file.data.count)-\(file.data.hashValue)" }

    /// Aperçus des fichiers joints au brouillon (images de signature exclues : elles portent un Content-ID).
    func loadComposeThumbs(_ files: [OutgoingAttachment]) async {
        guard AttachmentPrefs.shared.style != .none else { return }
        for file in files where file.contentID == nil {
            let key = Self.composeThumbKey(file), kind = AttachmentKind(filename: file.filename)
            guard composeThumbs[key] == nil, kind.previewable, !kind.canRunCode, file.data.count <= AttachmentKind.previewLimit else { continue }
            if Task.isCancelled { return }
            if let thumb = await Thumbnailer.make(file.data, filename: file.filename) { composeThumbs[key] = thumb }
        }
        if composeThumbs.count > 30 { composeThumbs = composeThumbs.filter { key, _ in files.contains { Self.composeThumbKey($0) == key } } }
    }

    /// Ouvre dans le Coup d'œil un fichier joint au brouillon.
    func previewOutgoing(_ file: OutgoingAttachment) {
        let folder = Self.previewFolder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let url = folder.appendingPathComponent(AttachmentFile.safeName(file.filename))
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try file.data.write(to: url)
            previewURL = url
        } catch {
            showSendToast(L("att.error"))
        }
    }

    /// Clic sur un aperçu : le Coup d'œil du fichier.
    func previewAttachment(position: Int, in attachments: [AttachmentInfo]) {
        guard let item = attachments.first(where: { $0.position == position }), let ref = ref(item) else { return }
        preview(ref)
    }

    // MARK: Aperçu

    private static var previewFolder: URL { FileManager.default.temporaryDirectory.appendingPathComponent("preview", isDirectory: true) }

    /// Les copies faites pour l'aperçu ne survivent pas à l'appli.
    static func clearPreviews() { try? FileManager.default.removeItem(at: previewFolder) }

    func preview(_ ref: AttachmentRef) {
        guard !AttachmentKind(filename: ref.name).canRunCode else { return }
        Task {
            guard let data = await bytes(of: ref) else { return }
            let folder = Self.previewFolder.appendingPathComponent(UUID().uuidString, isDirectory: true)
            let url = folder.appendingPathComponent(AttachmentFile.safeName(ref.name))
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try Data(data).write(to: url)
                previewURL = url
            } catch {
                showSendToast(L("att.error"))
            }
        }
    }

    // MARK: Enregistrement

    /// Un programme ou un script demande d'abord une confirmation.
    func save(_ refs: [AttachmentRef], confirmed: Bool = false) {
        guard !refs.isEmpty else { return }
        if !confirmed, refs.contains(where: { AttachmentKind(filename: $0.name).canRunCode }) {
            pendingCodeSave = refs
            return
        }
        pendingCodeSave = nil
        if refs.count == 1 { saveOne(refs[0]) } else { saveAll(refs) }
    }

    private func saveOne(_ ref: AttachmentRef) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = AttachmentFile.safeName(ref.name)
        present(panel) { [self] url in
            Task {
                guard let data = await bytes(of: ref) else { return }
                do {
                    try Data(data).write(to: url, options: .atomic)  // le panneau a déjà demandé avant de remplacer
                    showSendToast(L("att.saved"))
                } catch {
                    showSendToast(L("att.error"))
                }
            }
        }
    }

    private func saveAll(_ refs: [AttachmentRef]) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = L("att.save.here")
        present(panel) { [self] folder in
            Task {
                var written = 0
                for ref in refs {
                    guard let data = await bytes(of: ref) else { continue }
                    // Rien n'est jamais remplacé.
                    let url = AttachmentFile.freeURL(for: ref.name, in: folder) { FileManager.default.fileExists(atPath: $0.path) }
                    if (try? Data(data).write(to: url, options: .withoutOverwriting)) != nil { written += 1 }
                }
                showSendToast(written == refs.count ? L("att.saved") : L("att.saved.some", written, refs.count))
            }
        }
    }

    private func present(_ panel: NSSavePanel, then: @escaping (URL) -> Void) {
        let done: (NSApplication.ModalResponse) -> Void = { response in
            if response == .OK, let url = panel.url { then(url) }
        }
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            panel.beginSheetModal(for: window, completionHandler: done)
        } else {
            done(panel.runModal())
        }
    }

    /// « Voir le message » depuis la boîte.
    func showMessage(folderID: Int64, uid: UInt32) async {
        guard accountID(ofFolder: folderID) != nil else { return }
        closeSignatures()
        selectFolder(folderID)
        guard var summary = try? await store.summary(folderID: folderID, uid: uid) else { return }
        summary.folderID = folderID
        open(summary)
    }
}
