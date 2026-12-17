import Foundation

/// Le moteur d'un compte, de bout en bout : deux connexions IMAP (une pour le travail, une pour IDLE sur la Réception),
/// synchro continue des cinq dossiers principaux, tous les autres dossiers listés et synchronisés à l'ouverture
/// (`openFolder`), ouverture des messages à la demande, reconnexion automatique avec attente croissante.
/// Le serveur n'est modifié que par les actions explicites de l'utilisateur (`perform`).
public actor AccountSession {
    public enum State: Sendable, Equatable {
        case stopped
        /// Aucun mot de passe au Trousseau : l'interface doit le demander.
        case needsPassword
        case connecting
        case syncing(folder: String, fetched: Int)
        case online(since: Date)
        /// Connexion perdue ou impossible ; une nouvelle tentative est programmée.
        case offline(String)
        /// Mot de passe refusé par le serveur : inutile de réessayer tant qu'il n'a pas changé.
        case authFailed(String)
    }

    public let config: AccountConfig
    public let accountID: Int64
    private let store: MailStore
    private let secrets: SecretStore
    private let bodyCache: BodyCache

    public private(set) var state: State = .stopped
    private var listeners: [UUID: AsyncStream<State>.Continuation] = [:]
    private var tasks: [Task<Void, Never>] = []

    private var folderPaths: [FolderRole: String] = [:]
    private var folderIDs: [String: Int64] = [:]
    /// Dossiers hors des cinq principaux que l'utilisateur a ouverts : ils suivent ensuite les resynchros complètes.
    private var openedPaths: Set<String> = []
    /// Dossiers dont les compteurs (messages, non lus) restent à lire par STATUS ; traités par lots, après les demandes de l'utilisateur.
    private var statusQueue: [String] = []
    private var scanQueue: [String] = []
    private var scanRefused: Set<String> = []

    private struct BodyRequest {
        let id: UUID
        let folderPath: String
        let uid: UInt32
        let continuation: CheckedContinuation<[UInt8], Error>
    }
    private struct SyncRequest: Equatable {
        var role: FolderRole?  // nil (et `path` nil) : les cinq principaux et les dossiers ouverts
        var path: String? = nil  // un dossier précis, hors des cinq principaux
        var reconcile: Bool
    }
    private struct FolderDeleteRequest {
        let path: String
        let continuation: CheckedContinuation<Void, Error>
    }
    private var folderDeletes: [FolderDeleteRequest] = []
    private struct FolderCreateRequest {
        let path: String
        let continuation: CheckedContinuation<Void, Error>
    }
    private var folderCreates: [FolderCreateRequest] = []
    private struct FolderRenameRequest {
        let from: String
        let to: String
        let delimiter: String
        let continuation: CheckedContinuation<Void, Error>
    }
    private var folderRenames: [FolderRenameRequest] = []
    private var bodyRequests: [BodyRequest] = []
    private var syncQueue: [SyncRequest] = []

    private var failureListeners: [UUID: AsyncStream<String>.Continuation] = [:]
    private var wakeTask: Task<Void, Never>?

    private var workWaiter: CheckedContinuation<Void, Never>?
    private var workPending = false
    private var credentialsWaiters: [CheckedContinuation<Void, Never>] = []
    private var credentialsChanged = false
    private var reconnectRequested = false

    /// Intervalles (secondes) : IDLE renouvelé avant la coupure serveur (~30 min) ; resynchro complète de sécurité.
    private let idleRenewal: Duration
    private let fullSyncInterval: Duration
    private let bodyTimeout: Duration
    private let describeError: @Sendable (Error) -> String

    public init(
        config: AccountConfig, accountID: Int64, store: MailStore, secrets: SecretStore, bodyCache: BodyCache,
        idleRenewal: Duration = .seconds(25 * 60), fullSyncInterval: Duration = .seconds(10 * 60), bodyTimeout: Duration = .seconds(60),
        // Texte d'une erreur montrée à l'utilisateur : l'appli le fournit dans sa langue.
        describeError: @escaping @Sendable (Error) -> String = { AccountSession.describe($0) }
    ) {
        self.describeError = describeError
        self.config = config
        self.accountID = accountID
        self.store = store
        self.secrets = secrets
        self.bodyCache = bodyCache
        self.idleRenewal = idleRenewal
        self.fullSyncInterval = fullSyncInterval
        self.bodyTimeout = bodyTimeout
    }

    // MARK: Interface publique

    /// Flux des états (l'état courant est émis tout de suite).
    public func states() -> AsyncStream<State> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<State>.makeStream(bufferingPolicy: .bufferingNewest(4))
        listeners[id] = continuation
        continuation.yield(state)
        continuation.onTermination = { [weak self] _ in Task { await self?.removeListener(id) } }
        return stream
    }

    public func start() {
        guard tasks.isEmpty else { return }
        tasks = [
            Task { await self.workLoop() },
            Task { await self.idleLoop() },
            Task { await self.timerLoop() },
        ]
    }

    public func stop() {
        tasks.forEach { $0.cancel() }
        tasks = []
        wakeTask?.cancel()
        failPending(MoteurError.offline)
        signalWork()
        wakeCredentialWaiters()
        setState(.stopped)
    }

    /// Action de l'utilisateur : appliquée tout de suite dans la base, envoyée au serveur après `delay` (le temps de l'annuler).
    /// Hors ligne, elle attend la reconnexion. Rend les identifiants à passer à `undo`.
    @discardableResult
    public func perform(_ action: MailAction, folderID: Int64, uids: [UInt32], delay: Duration = .zero) async throws -> [Int64] {
        let seconds = Double(delay.components.seconds) + Double(delay.components.attoseconds) / 1e18
        let ids = try await store.enqueue(
            action, accountID: accountID, folderID: folderID, uids: uids, notBefore: Date().addingTimeInterval(seconds))
        signalWork()
        return ids
    }

    /// Annule des actions pas encore envoyées. Rend le nombre d'actions défaites (0 : trop tard).
    @discardableResult
    public func undo(_ ids: [Int64]) async throws -> Int {
        try await store.cancelOps(ids)
    }

    /// Messages à montrer quand le serveur refuse une action (elle a alors été défaite ici).
    public func actionFailures() -> AsyncStream<String> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<String>.makeStream()
        failureListeners[id] = continuation
        continuation.onTermination = { [weak self] _ in Task { await self?.removeFailureListener(id) } }
        return stream
    }

    private func removeFailureListener(_ id: UUID) { failureListeners.removeValue(forKey: id) }

    /// Resynchronisation complète demandée par l'utilisateur.
    public func refresh() {
        queueSync(role: nil, reconcile: true)
    }

    /// À appeler après un changement de mot de passe au Trousseau.
    public func credentialsDidChange() {
        credentialsChanged = true
        wakeCredentialWaiters()
    }

    /// L'utilisateur ouvre un dossier hors des cinq principaux : synchro tout de suite, puis avec les resynchros suivantes.
    public func openFolder(path: String) {
        openedPaths.insert(path)
        queueSync(role: nil, path: path, reconcile: true)
    }

    public func folderID(for role: FolderRole) -> Int64? {
        folderPaths[role].flatMap { folderIDs[$0] }
    }

    /// Le message complet (cache d'abord, sinon téléchargé par la connexion de travail, en priorité sur la synchro).
    public func messageBytes(folderID: Int64, folderPath: String, uidValidity: UInt32, uid: UInt32) async throws -> [UInt8] {
        if let cached = try await bodyCache.get(folderID: folderID, uidValidity: uidValidity, uid: uid) { return cached }
        switch state {
        case .stopped, .needsPassword, .authFailed, .offline: throw MoteurError.offline
        default: break
        }
        let bytes = try await withThrowingTaskGroup(of: [UInt8].self) { group in
            group.addTask { try await self.requestBody(folderPath: folderPath, uid: uid) }
            group.addTask {
                try await Task.sleep(for: self.bodyTimeout)
                throw MoteurError.timedOut
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw MoteurError.offline }
            return first
        }
        try? await bodyCache.put(bytes, folderID: folderID, uidValidity: uidValidity, uid: uid)
        return bytes
    }

    // MARK: États

    private func setState(_ new: State) {
        guard new != state else { return }
        state = new
        for c in listeners.values { c.yield(new) }
    }

    private func removeListener(_ id: UUID) { listeners.removeValue(forKey: id) }

    // MARK: Files d'attente

    private func queueSync(role: FolderRole?, path: String? = nil, reconcile: Bool) {
        let request = SyncRequest(role: role, path: path, reconcile: reconcile)
        if syncQueue.contains(request) || syncQueue.contains(SyncRequest(role: nil, reconcile: true)) { return }
        syncQueue.append(request)
        signalWork()
    }

    private func requestBody(folderPath: String, uid: UInt32) async throws -> [UInt8] {
        let id = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[UInt8], Error>) in
                bodyRequests.append(BodyRequest(id: id, folderPath: folderPath, uid: uid, continuation: continuation))
                signalWork()
            }
        } onCancel: {
            Task { await self.cancelBody(id) }
        }
    }

    private func cancelBody(_ id: UUID) {
        if let i = bodyRequests.firstIndex(where: { $0.id == id }) {
            bodyRequests.remove(at: i).continuation.resume(throwing: CancellationError())
        }
    }

    /// Supprime un dossier sur le serveur, puis ici. Action explicite de l'utilisateur ; refusée pour un dossier principal.
    /// Attend la connexion ; le serveur peut refuser (dossier avec sous-dossiers, droits) : l'erreur remonte.
    public func deleteFolder(path: String) async throws {
        guard !folderPaths.values.contains(path) else { throw MoteurError.commandFailed("DELETE : dossier principal") }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            folderDeletes.append(FolderDeleteRequest(path: path, continuation: continuation))
            signalWork()
        }
    }

    /// Crée un dossier sur le serveur, puis relit la liste pour l'enregistrer ici. Le serveur peut refuser (nom déjà pris, droits).
    public func createFolder(path: String) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            folderCreates.append(FolderCreateRequest(path: path, continuation: continuation))
            signalWork()
        }
    }

    /// Renomme un dossier (et ses sous-dossiers) sur le serveur, puis ici. Refusé pour un dossier principal ; le serveur peut refuser.
    public func renameFolder(from old: String, to new: String, delimiter: String) async throws {
        guard !folderPaths.values.contains(old) else { throw MoteurError.commandFailed("RENAME : dossier principal") }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            folderRenames.append(FolderRenameRequest(from: old, to: new, delimiter: delimiter, continuation: continuation))
            signalWork()
        }
    }

    private func serve(_ request: FolderRenameRequest, _ session: IMAPSession, current: inout String?) async throws {
        do {
            if let open = current, open == request.from || open.hasPrefix(request.from + request.delimiter) {
                current = nil  // un dossier ouvert ne se renomme pas : on se replace sur la Réception
                if let inbox = folderPaths[.inbox] { _ = try await session.examine(inbox); current = inbox }
            }
            try await session.renameFolder(from: request.from, to: request.to)
            try await store.renameFolder(accountID: accountID, from: request.from, to: request.to, delimiter: request.delimiter)
            openedPaths = Set(openedPaths.map { $0 == request.from || $0.hasPrefix(request.from + request.delimiter) ? request.to + $0.dropFirst(request.from.count) : $0 })
            try await discoverFolders(session)
            request.continuation.resume()
        } catch let error as MoteurError {
            request.continuation.resume(throwing: error)
            if case .commandFailed = error { return }
            throw error
        } catch {
            request.continuation.resume(throwing: error)
            throw error
        }
    }

    private func serve(_ request: FolderCreateRequest, _ session: IMAPSession) async throws {
        do {
            try await session.createFolder(request.path)
            try await discoverFolders(session)
            request.continuation.resume()
        } catch let error as MoteurError {
            request.continuation.resume(throwing: error)
            if case .commandFailed = error { return }  // refus ponctuel : la connexion reste bonne
            throw error
        } catch {
            request.continuation.resume(throwing: error)
            throw error
        }
    }

    private func serve(_ request: FolderDeleteRequest, _ session: IMAPSession, current: inout String?) async throws {
        do {
            if current == request.path {  // un dossier ouvert ne se supprime pas : on se replace sur la Réception
                current = nil
                if let inbox = folderPaths[.inbox] { _ = try await session.examine(inbox); current = inbox }
            }
            try await session.deleteFolder(request.path)
            try await store.removeFolder(accountID: accountID, path: request.path)
            folderIDs.removeValue(forKey: request.path)
            openedPaths.remove(request.path)
            request.continuation.resume()
        } catch let error as MoteurError {
            request.continuation.resume(throwing: error)
            if case .commandFailed = error { return }  // refus ponctuel : la connexion reste bonne
            throw error
        } catch {
            request.continuation.resume(throwing: error)
            throw error
        }
    }

    private func failPending(_ error: Error) {
        let deletes = folderDeletes
        folderDeletes = []
        for r in deletes { r.continuation.resume(throwing: error) }
        let creates = folderCreates
        folderCreates = []
        for r in creates { r.continuation.resume(throwing: error) }
        let renames = folderRenames
        folderRenames = []
        for r in renames { r.continuation.resume(throwing: error) }
        let pending = bodyRequests
        bodyRequests = []
        for r in pending { r.continuation.resume(throwing: error) }
    }

    private func signalWork() {
        if let w = workWaiter { workWaiter = nil; w.resume() } else { workPending = true }
    }

    private func waitForWork() async {
        if workPending { workPending = false; return }
        await withCheckedContinuation { workWaiter = $0 }
    }

    private func waitForCredentials() async {
        if credentialsChanged { credentialsChanged = false; return }
        await withCheckedContinuation { credentialsWaiters.append($0) }
        credentialsChanged = false
    }

    private func wakeCredentialWaiters() {
        let waiters = credentialsWaiters
        credentialsWaiters = []
        for w in waiters { w.resume() }
    }

    // MARK: Connexion de travail

    private func password() -> String? {
        guard let p = try? secrets.password(for: config.secretKey), !p.isEmpty else { return nil }
        return p
    }

    /// Une autorisation retirée par Google ou Microsoft se traite comme un mot de passe refusé : il faut se reconnecter.
    private func credential(_ stored: String) async throws -> String {
        do {
            return try await OAuthCredential.resolve(stored, key: config.secretKey, store: secrets)
        } catch OAuthError.revoked {
            throw MoteurError.authenticationFailed(OAuthCredential.revokedDetail)
        }
    }

    private func workLoop() async {
        var backoff: Double = 2
        while !Task.isCancelled {
            guard let stored = password() else {
                setState(.needsPassword)
                await waitForCredentials()
                continue
            }
            setState(.connecting)
            do {
                // Compte Google ou Microsoft : jeton d'accès renouvelé si besoin (et réenregistré au Trousseau).
                let password = try await credential(stored)
                try await IMAPSession.withSession(endpoint: config.endpoint) { session in
                    try await session.login(username: config.username, password: password)
                    let features = try await session.features()
                    try await self.discoverFolders(session)
                    backoff = 2
                    try await self.store.releaseOps(accountID: self.accountID)
                    self.queueSync(role: nil, reconcile: true)
                    try await self.serveLoop(session, features: features)
                }
            } catch {
                if Task.isCancelled || error is CancellationError { break }
                failPending(error)
                if case MoteurError.authenticationFailed(let detail) = error {
                    setState(.authFailed(detail))
                    await waitForCredentials()
                    continue
                }
                setState(.offline(describeError(error)))
                try? await Task.sleep(for: .seconds(backoff))
                backoff = min(backoff * 2, 300)
            }
        }
    }

    private func discoverFolders(_ session: IMAPSession) async throws {
        let listing = try await session.listFolders()
        folderPaths = FolderRole.assign(listing)
        // Tous les dossiers sélectionnables sont enregistrés (donc visibles) ; seuls les cinq principaux ont un rôle et sont suivis en continu.
        var ids: [String: Int64] = [:]
        // Les indésirables : annoncés par le serveur, sinon reconnus au nom (le filtrage a besoin de ce dossier).
        let junkPath = (listing.first { $0.selectable && $0.role == "junk" }
            ?? listing.first { $0.selectable && ["junk", "spam", "indésirables"].contains($0.path.lowercased()) })?.path
        for folder in listing where folder.selectable {
            let mainRole = folderPaths.first(where: { $0.value == folder.path })?.key.rawValue
            let role = mainRole ?? (folder.path == junkPath ? "junk" : nil)
            ids[folder.path] = try await store.ensureFolder(accountID: accountID, path: folder.path, role: role, delimiter: folder.delimiter).id
        }
        folderIDs = ids
        openedPaths.formIntersection(ids.keys)
        try await store.pruneFolders(accountID: accountID, keeping: Array(ids.keys))
        queueStatusSweep()
    }

    /// Compteurs de tous les dossiers jamais ouverts : les cinq principaux et les dossiers ouverts ont déjà leurs messages en base.
    private func queueStatusSweep() {
        let synced = Set(folderPaths.values).union(openedPaths)
        statusQueue = folderIDs.keys.filter { !synced.contains($0) }.sorted()
    }

    /// Lit les compteurs d'un lot de dossiers (`STATUS`, lecture seule) puis les enregistre. Un refus ponctuel n'interrompt rien.
    private func runStatusBatch(_ session: IMAPSession) async throws {
        var results: [(path: String, counts: FolderCounts)] = []
        var attempted: Set<String> = []
        for path in Array(statusQueue.prefix(25)) {
            // Un message à ouvrir ou une synchro demandée passe avant la suite des compteurs (au moins un dossier par tour).
            if !attempted.isEmpty, !bodyRequests.isEmpty || !syncQueue.isEmpty { break }
            attempted.insert(path)
            do { results.append((path, try await session.status(path))) } catch MoteurError.commandFailed { continue }
        }
        statusQueue.removeAll { attempted.contains($0) }  // par valeur : la file a pu être refaite pendant les attentes
        try await store.setFolderStatuses(accountID: accountID, results)
    }

    /// Envoie au serveur les actions arrivées à échéance, dossier par dossier. Rend faux s'il n'y avait rien.
    private func runPendingOps(_ session: IMAPSession, features: IMAPSession.Features) async throws -> Bool {
        let ops = try await store.claimDueOps(accountID: accountID)
        guard !ops.isEmpty else { return false }
        var remaining = ops[...]
        while let first = remaining.first {
            // Un lot : mêmes dossier, validité et action, dans l'ordre des demandes.
            let batch = Array(remaining.prefix { $0.folderID == first.folderID && $0.uidValidity == first.uidValidity && $0.action == first.action })
            remaining = remaining.dropFirst(batch.count)
            do {
                let status = try await session.select(first.folderPath)
                guard status.uidValidity == first.uidValidity else {
                    try await store.failOps(batch.map(\.id))  // les UID visés ne désignent plus les mêmes messages
                    continue
                }
                let uids = batch.map(\.uid)
                switch first.action {
                case .seen(let on): try await session.setFlag(.seen, to: on, uids: uids)
                case .flagged(let on): try await session.setFlag(.flagged, to: on, uids: uids)
                case .label(let label): try await session.setLabel(label, uids: uids)
                case .move(let target): try await session.move(uids: uids, to: target, features: features)
                case .delete: try await session.delete(uids: uids, features: features)
                }
                try await store.completeOps(batch)
                if case .move(let target) = first.action { refreshAfterMove(to: target) }
            } catch let error as MoteurError {
                switch error {
                case .commandFailed, .protocolViolation, .unsafeMove:
                    try await store.failOps(batch.map(\.id))
                    for listener in failureListeners.values { listener.yield(describeError(error)) }
                default:
                    throw error  // connexion perdue : les actions seront reprises après la reconnexion
                }
            }
        }
        return true
    }

    /// La destination d'un déplacement : on la resynchronise si elle est suivie, sinon on relit ses compteurs.
    private func refreshAfterMove(to path: String) {
        if let role = folderPaths.first(where: { $0.value == path })?.key {
            queueSync(role: role, reconcile: false)
        } else if openedPaths.contains(path) {
            queueSync(role: nil, path: path, reconcile: false)
        } else if folderIDs[path] != nil, !statusQueue.contains(path) {
            statusQueue.append(path)
        }
    }

    /// Réveille la boucle quand la prochaine action différée arrive à échéance.
    private func scheduleWake() async throws {
        wakeTask?.cancel()
        guard let next = try await store.nextOpDate(accountID: accountID) else { return }
        wakeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0.05, next.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            await self?.signalWork()
        }
    }

    private func serveLoop(_ session: IMAPSession, features: IMAPSession.Features) async throws {
        var current: String?
        while true {
            try Task.checkCancellation()
            if !bodyRequests.isEmpty {
                let request = bodyRequests.removeFirst()
                current = try await serve(request, session, current: current)
                continue
            }
            if !folderDeletes.isEmpty {
                try await serve(folderDeletes.removeFirst(), session, current: &current)
                continue
            }
            if !folderRenames.isEmpty {
                try await serve(folderRenames.removeFirst(), session, current: &current)
                continue
            }
            if !folderCreates.isEmpty {
                try await serve(folderCreates.removeFirst(), session)
                continue
            }
            if try await runPendingOps(session, features: features) {
                current = nil  // un dossier a été ouvert en écriture : on le rouvrira en lecture au besoin
                continue
            }
            if !syncQueue.isEmpty {
                let request = syncQueue.removeFirst()
                try await runSync(request, session, current: &current)
                continue
            }
            if !statusQueue.isEmpty {
                try await runStatusBatch(session)
                continue
            }
            if !scanQueue.isEmpty {  // en dernier : rien d'attendu par l'utilisateur
                try await runScanBatch(session, current: &current)
                continue
            }
            if case .online = state {} else { setState(.online(since: Date())) }
            try await scheduleWake()
            await waitForWork()
            if reconnectRequested { reconnectRequested = false; throw MoteurError.offline }
        }
    }

    /// Rend le dossier sélectionné après la commande (`nil` si on ne sait plus).
    private func serve(_ request: BodyRequest, _ session: IMAPSession, current: String?) async throws -> String? {
        var selected = current
        do {
            if selected != request.folderPath {
                selected = nil
                _ = try await session.examine(request.folderPath)
                selected = request.folderPath
            }
            request.continuation.resume(returning: try await session.fetchMessage(uid: request.uid))
            return selected
        } catch let error as MoteurError {
            request.continuation.resume(throwing: error)
            switch error {
            case .commandFailed, .messageTooLarge, .protocolViolation: return selected  // refus ponctuel : la connexion reste bonne
            default: throw error
            }
        } catch {
            request.continuation.resume(throwing: error)
            throw error
        }
    }

    private func runSync(_ request: SyncRequest, _ session: IMAPSession, current: inout String?) async throws {
        var targets: [(path: String, role: String?)] = []
        if let path = request.path {
            targets = [(path, nil)]
        } else if let role = request.role {
            if let path = folderPaths[role] { targets = [(path, role.rawValue)] }
        } else {
            targets = FolderRole.syncOrder.compactMap { role in folderPaths[role].map { ($0, role.rawValue) } }
            let main = Set(targets.map(\.path))
            targets += openedPaths.subtracting(main).sorted().map { ($0, nil) }
            queueStatusSweep()  // resynchro complète : les compteurs des autres dossiers sont relus aussi
        }
        let engine = SyncEngine(store: store, batchSize: 1000)
        for target in targets {
            let path = target.path
            setState(.syncing(folder: path, fetched: 0))
            current = path
            do {
                _ = try await engine.syncFolder(
                    session: session, accountID: accountID, path: path, role: target.role, reconcile: request.reconcile,
                    progress: { [weak self] fetched in Task { await self?.reportProgress(path, fetched) } },
                    between: { [self] s, p in try await self.serveBodies(s, whileSyncing: p) })
            } catch MoteurError.commandFailed where target.role == nil {
                // Dossier ouvert puis supprimé ou refusé par le serveur : on l'oublie, la connexion reste bonne.
                openedPaths.remove(path)
                current = nil
            }
        }
        if let inbox = folderPaths[.inbox], targets.contains(where: { $0.path == inbox }) {
            try await completeSignals(session, inbox: inbox, current: &current)
            try await applyFilter()
        } else if targets.contains(where: { $0.role == nil }) {
            // Un autre dossier, dont les Indésirables (synchronisés une fois ouverts) : les expéditeurs bloqués vers la
            // Corbeille y sont repris.
            try await applyFilter()
        }
        // Structure des messages (pièces jointes, aperçu) de chaque dossier synchronisé ; la boîte « Pièces jointes » ne montre que ses rôles.
        for target in targets where !scanQueue.contains(target.path) && !scanRefused.contains(target.path) {
            scanQueue.append(target.path)
        }
        if syncQueue.isEmpty, bodyRequests.isEmpty { setState(.online(since: Date())) }
    }

    /// Un lot de la liste des pièces jointes : la structure des messages, sans les fichiers.
    private func runScanBatch(_ session: IMAPSession, current: inout String?) async throws {
        guard let path = scanQueue.first else { return }
        guard let folderID = folderIDs[path] else { scanQueue.removeFirst(); return }
        let uids = try await store.uidsToScan(folderID: folderID)
        guard let high = uids.first, let low = uids.last else { scanQueue.removeFirst(); return }
        if current != path {
            current = nil
            _ = try await session.examine(path)
            current = path
        }
        // Une réponse illisible couperait la connexion à chaque essai : le dossier est alors laissé de côté.
        scanRefused.insert(path)
        let found = try await session.fetchAttachmentList(uids: low...high)
        scanRefused.remove(path)
        // L'aperçu : seulement le début de la partie de texte, une commande par numéro de section.
        var previews: [UInt32: String] = [:]
        let wanted = Set(uids)
        let groups = Dictionary(grouping: found.texts.filter { wanted.contains($0.key) }, by: { $0.value.section })
        for (section, members) in groups {
            let limit = members.map(\.value.byteLimit).max() ?? 2048
            guard let bytes = try? await session.fetchPartStart(uids: members.map(\.key), section: section, bytes: limit) else { continue }
            for (uid, part) in members {
                if let raw = bytes[uid], let text = MessagePreview.make(from: Array(raw.prefix(part.byteLimit)), part: part) { previews[uid] = text }
            }
        }
        try await store.saveAttachments(found.attachments, previews: previews, scanned: uids, folderID: folderID)
    }

    /// Les messages synchronisés avant le filtrage n'ont pas tous leurs en-têtes : on complète les plus récents de la Réception.
    private func completeSignals(_ session: IMAPSession, inbox: String, current: inout String?) async throws {
        guard let folderID = folderIDs[inbox] else { return }
        var missing = try await store.uidsMissingSignals(folderID: folderID).sorted(by: >)
        guard !missing.isEmpty else { return }
        _ = try await session.examine(inbox)
        current = inbox
        while !missing.isEmpty {
            let chunk = Array(missing.prefix(500))
            missing.removeFirst(chunk.count)
            guard let low = chunk.last, let high = chunk.first else { break }
            let raws = try await session.fetchHeaders(uids: low...high)
            let stored = raws.map {
                StoredMessage(uid: $0.uid, flags: $0.flags, internalAt: $0.internalAt, size: $0.size, headers: HeaderParser.parse($0.headerBytes))
            }
            try await store.setSignals(stored, folderID: folderID, uids: Set(chunk))
            try await serveBodies(session, whileSyncing: inbox)
        }
    }

    /// Juge les nouveaux messages de la Réception et met en file les déplacements décidés (blocage, rangement activé).
    public func applyFilter() async throws {
        for move in try await store.runFilter(accountID: accountID) {
            try await store.enqueue(.move(to: move.target), accountID: accountID, folderID: move.folderID, uids: move.uids)
        }
        signalWork()
    }

    /// Réglage ou correction changée : on rejuge sans attendre la prochaine synchro (les erreurs restent sans effet).
    public func refilter() async {
        try? await applyFilter()
    }

    /// Bloque un expéditeur et, sur demande, range aussi ses messages déjà reçus.
    public func block(_ sender: BlockedSender, includingExisting: Bool) async throws {
        try await store.block([sender])
        guard includingExisting else { return }
        let role: String = sender.action == .trash ? "trash" : "junk"
        let folders = try await store.folderSummaries(accountID: accountID)
        guard let target = folders.first(where: { $0.role == role })?.path else { return }
        for (folderID, uids) in try await store.messagesFrom(sender.pattern, accountID: accountID, includingJunk: sender.action == .trash) {
            try await store.enqueue(.move(to: target), accountID: accountID, folderID: folderID, uids: uids)
        }
        signalWork()
    }

    private func reportProgress(_ path: String, _ fetched: Int) {
        if case .syncing = state { setState(.syncing(folder: path, fetched: fetched)) }
    }

    /// Entre deux fenêtres de synchro : ouvre les messages demandés, puis remet la connexion sur le dossier en cours de synchro.
    private func serveBodies(_ session: IMAPSession, whileSyncing path: String) async throws {
        var selected: String? = path
        var served = false
        while !bodyRequests.isEmpty {
            let request = bodyRequests.removeFirst()
            selected = try await serve(request, session, current: selected)
            served = true
        }
        if served, selected != path { _ = try await session.examine(path) }
    }

    // MARK: Connexion IDLE (Réception)

    private func idleLoop() async {
        var backoff: Double = 2
        while !Task.isCancelled {
            guard let stored = password() else { await waitForCredentials(); continue }
            guard let inbox = await waitForInboxPath() else { continue }
            do {
                let password = try await credential(stored)
                try await IMAPSession.withSession(endpoint: config.endpoint) { session in
                    try await session.login(username: config.username, password: password)
                    _ = try await session.examine(inbox)
                    backoff = 2
                    while true {
                        try Task.checkCancellation()
                        switch try await session.idle(timeout: self.idleRenewal) {
                        case .newMessages: self.queueSync(role: .inbox, reconcile: false)
                        case .changed: self.queueSync(role: .inbox, reconcile: true)
                        case .timedOut: break
                        }
                    }
                }
            } catch {
                if Task.isCancelled || error is CancellationError { break }
                if case MoteurError.authenticationFailed = error { await waitForCredentials(); continue }
                // La connexion IDLE est tombée : le serveur est sans doute injoignable. On force aussi la reconnexion de la connexion de travail.
                reconnectRequested = true
                signalWork()
                try? await Task.sleep(for: .seconds(backoff))
                backoff = min(backoff * 2, 300)
            }
        }
    }

    private func waitForInboxPath() async -> String? {
        while !Task.isCancelled {
            if let path = folderPaths[.inbox] { return path }
            try? await Task.sleep(for: .milliseconds(300))
        }
        return nil
    }

    private func timerLoop() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: fullSyncInterval)
            if Task.isCancelled { break }
            if case .online = state { queueSync(role: nil, reconcile: true) }
        }
    }

    public static func describe(_ error: Error) -> String {
        if let e = error as? MoteurError { return e.description }
        return String(describing: error)
    }
}
