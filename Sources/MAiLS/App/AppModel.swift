import AppKit
import MAiLSCore
import Observation
import SwiftUI
import Translation

/// État de l'application : compte, dossiers, liste, message ouvert. Tout ce qui touche au réseau ou à la base passe par `MAiLSCore`.
@MainActor
@Observable
final class AppModel {
    enum ReaderState {
        case none
        case loading
        case ready(ReadableMessage, MessageSummary)
        case failed(String)
    }

    enum ReaderMode: Hashable { case reading, original }

    let store: MailStore
    let bodyCache: BodyCache
    let secrets: KeychainSecretStore

    let compose = ComposeState()
    let modes = ModesState()
    private(set) var accounts: [AccountConfig] = []
    /// Compte dont la barre latérale montre l'arbre et sur lequel agissent les commandes.
    private(set) var account: AccountConfig?
    private(set) var sessions: [Int64: AccountSession] = [:]
    private(set) var states: [Int64: AccountSession.State] = [:]
    private(set) var foldersByAccount: [Int64: [FolderSummary]] = [:]
    /// Boîte commune ouverte (`inbox` ou `sent`), à la place d'un dossier.
    private(set) var unified: FolderRole?
    /// « Reportés » ou « À relancer », à la place d'un dossier.
    private(set) var box: MessageQuery.Box?
    var snoozedCount = 0
    var followUpCount = 0
    /// Messages étiquetés, par étiquette (boîte « À traiter »).
    var labelCounts: [FlagLabel: Int] = [:]
    /// Après F (étiquette) ou ⇧F (échéance), la touche suivante choisit.
    var labelKey: LabelKey?
    @ObservationIgnored var laterWatch: Task<Void, Never>?
    /// Palette ⌘K et son texte de départ.
    var showPalette = false
    var paletteQuery = ""
    /// Fenêtre « Reporter jusqu'au… ».
    var pickingSnooze = false
    var session: AccountSession? { account?.id.flatMap { sessions[$0] } }
    var syncState: AccountSession.State { account?.id.flatMap { states[$0] } ?? .stopped }
    private(set) var folders: [FolderSummary] = []
    private(set) var query: MessageQuery?
    /// Incrémenté à chaque changement de données : la liste se recharge.
    private(set) var listRevision = 0
    /// Nombre de lignes de la liste (renseigné par la liste), pour afficher « aucun message ».
    private(set) var listCount = 0
    private(set) var reader: ReaderState = .none
    /// Images distantes du message ouvert en cours de téléchargement (à la demande de l'utilisateur).
    private(set) var loadingRemoteImages = false
    private(set) var selectedUID: UInt32?
    private(set) var selectedMessage: MessageSummary?
    /// Déplacements encore annulables (le plus récent en dernier).
    private(set) var undoableMoves: [[Int64]] = []
    /// Ce qu'un déplacement encore annulable a appris à MAiLS.
    @ObservationIgnored private var lessons: [[Int64]: (sample: SortSample, folder: String)] = [:]
    /// Après un déplacement, la liste choisit le message qui prend la place.
    var advanceSelection = false
    /// Temps laissé pour annuler un déplacement avant qu'il parte au serveur.
    static let undoDelay: Duration = .seconds(8)
    var readerMode: ReaderMode = .reading
    /// Mode Signatures de la fenêtre principale.
    var showSignatures = false
    @ObservationIgnored private(set) lazy var signatures = SignaturesModel(store: store, folder: dataFolder)
    @ObservationIgnored var dataFolder = FileManager.default.temporaryDirectory
    let sorting = SortingState()
    /// Panneau d'export PDF du message ouvert, et dernier fichier écrit.
    var exporting = false
    /// Lien « mailto: » reçu, montré dans une fiche.
    var mailto: (link: Mailto, url: URL)?
    /// Lien « mailto: » reçu avant que les comptes soient chargés (MAiLS lancée par le lien).
    var pendingMailto: (link: Mailto, url: URL)?
    var exported: URL?
    var readerIsReady: Bool { if case .ready = reader { true } else { false } }
    @ObservationIgnored private(set) lazy var agent = AgentModel(secrets: secrets)
    // Filtrage (méthodes dans AppModel+Filter.swift).
    /// Vue « Publicités » ou « Suspects » de la Réception.
    private(set) var smartFilter: Verdict?
    var filterStats = FilterStats()
    var filterSettings = FilterSettings()
    var blockedSenders: [BlockedSender] = []
    var trustedSenders: [String] = []
    /// Avis du filtrage sur le message ouvert.
    var filterDetail: FilterDetail?
    /// Désabonnement (méthodes dans AppModel+Unsubscribe.swift).
    var confirmingUnsubscribe: UnsubscribeRequest?
    var unsubscribeStates: [String: UnsubscribeState] = [:]
    var unsubscribedDate: Date?
    /// Sélection multiple (méthodes dans AppModel+Bulk.swift).
    var bulk: [MessageSummary] = []
    /// Messages glissés depuis la liste, en attente d'être déposés sur un dossier.
    var draggedMessages: [MessageSummary] = [] { didSet { if draggedMessages.isEmpty { dropTarget = nil } } }
    /// Dossier (ou boîte commune) survolé par les messages glissés : son contour s'allume.
    var dropTarget: String?
    var pendingBulkRole: String?
    var pendingDelete: DeleteRequest?
    var pendingFolderDelete: FolderSummary?
    /// Feuille « Nouveau dossier » ouverte (méthodes dans AppModel+NewFolder.swift).
    var folderCreation: FolderCreation?
    /// Boîte « Pièces jointes » (méthodes dans AppModel+Attachments.swift).
    private(set) var attachmentsShown = false
    var attachmentGroup = AttachmentGroup.all
    var attachmentEntries: [AttachmentEntry] = []
    var attachmentTotal = 0
    var previewURL: URL?
    /// Aperçus des pièces jointes déjà rendus, par « dossier-uid » puis par rang (maquette `apercu_pj.html`).
    var attachmentThumbs: [String: [Int: AttachmentThumb]] = [:]
    /// Les mêmes pour les fichiers joints au message en cours d'écriture, par `composeThumbKey`.
    var composeThumbs: [String: AttachmentThumb] = [:]
    var pendingCodeSave: [AttachmentRef]?
    /// Détail d'une action refusée par le serveur, affiché dans une fenêtre Socle.
    var actionFailure: String?
    /// Résumé et traduction du message ouvert (méthodes dans AppModel+Intelligence.swift).
    var summaryText = Insight.none
    var translation = Insight.none {
        didSet { if case .done = translation {} else { translatedHTML = nil } }
    }
    /// Version mise en page traduite, montrée tant que la traduction est affichée.
    var translatedHTML: String?
    var foreignLanguage: Locale.Language?
    var translationRequest: TranslationSession.Configuration?
    /// Feuille « Bloquer cet expéditeur » ouverte sur la fenêtre.
    var blockRequest: BlockRequest?
    var showSetup = false
    /// Compte que la feuille doit corriger (mot de passe refusé…) ; `nil` : un nouveau.
    var editedAccount: AccountConfig?
    var setupError: String?
    var showRemoveConfirmation = false
    /// Compte dont la suppression est demandée dans Réglages › Comptes (confirmation dans la fenêtre des réglages).
    var settingsRemoval: AccountConfig?
    /// Barre latérale masquée (⌥⌘S), retenue d'un lancement à l'autre.
    private(set) var sidebarHidden = UserDefaults.standard.bool(forKey: "sidebarHidden")
    /// Incrémenté pour demander le focus du champ de recherche (⌘F).
    private(set) var focusSearchTick = 0
    /// Incrémenté pour demander le focus du champ « Aller à un dossier » (⌘J).
    private(set) var focusJumpTick = 0
    /// Arbre des dossiers sans rôle (les principaux ont leur place fixe en haut de la barre latérale).
    private(set) var tree: [FolderNode] = []
    /// Chemins bruts des niveaux dépliés (retenus d'un lancement à l'autre).
    private(set) var expandedPaths: Set<String> = []
    /// Dossiers créés dans MAiLS : ils restent visibles même vides (sinon « masquer les dossiers vides » les ferait disparaître).
    private(set) var createdPaths: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "createdFolders") ?? [])
    /// Après un renommage : les niveaux dépliés et les dossiers gardés visibles suivent le nouveau nom.
    func movePaths(from old: String, to new: String, delimiter: String) {
        func moved(_ path: String) -> String { path == old || path.hasPrefix(old + delimiter) ? new + path.dropFirst(old.count) : path }
        expandedPaths = Set(expandedPaths.map(moved))
        createdPaths = Set(createdPaths.map(moved))
        UserDefaults.standard.set(Array(createdPaths.suffix(300)), forKey: "createdFolders")
        persistExpanded()
    }

    func keepVisible(_ path: String) {
        createdPaths.insert(path)
        UserDefaults.standard.set(Array(createdPaths.suffix(300)), forKey: "createdFolders")
    }
    var hideEmptyFolders = false {
        didSet { if oldValue != hideEmptyFolders { UserDefaults.standard.set(hideEmptyFolders, forKey: Self.hideEmptyKey) } }
    }
    /// Texte de « Aller à un dossier » et ligne choisie parmi les résultats.
    var jumpText = "" {
        didSet { if oldValue != jumpText { jumpIndex = 0 } }
    }
    var jumpIndex = 0

    var selectedFolderID: Int64? {
        didSet {
            guard oldValue != selectedFolderID else { return }
            selectedUID = nil
            selectedMessage = nil
            reader = .none
            filterDetail = nil
            rebuildQuery()
            openSelectedFolderIfNeeded()
            expandAncestorsOfSelection()
        }
    }
    /// Une ligne par conversation dans les listes.
    var groupThreads = UserDefaults.standard.object(forKey: "groupThreads") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(groupThreads, forKey: "groupThreads")
            clearSelection()
            rebuildQuery()
        }
    }
    /// Messages de la conversation ouverte, des plus anciens aux plus récents (vide : message seul).
    private(set) var conversation: [ThreadMessage] = []
    /// Texte des messages précédents, lu au besoin.
    private(set) var conversationTexts: [String: String] = [:]
    var searchText = "" {
        didSet { if oldValue != searchText { rebuildQuery() } }
    }

    private var observers: [Int64: [Task<Void, Never>]] = [:]
    private var storeObserver: Task<Void, Never>?
    @ObservationIgnored private var changedFolders: Set<Int64> = []
    @ObservationIgnored private var changeFlush: Task<Void, Never>?
    private var openTask: Task<Void, Never>?
    private var prefetchTask: Task<Void, Never>?
    private var openFolderTask: Task<Void, Never>?
    private var deferFolderOpen = false
    var started = false

    init(store: MailStore, bodyCache: BodyCache, secrets: KeychainSecretStore) {
        self.store = store
        self.bodyCache = bodyCache
        self.secrets = secrets
        // En arrière-plan, rendre la mémoire des caches SQLite (ils se reremplissent à la demande).
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) {
            [store, bodyCache] _ in
            store.releaseMemory()
            bodyCache.releaseMemory()
        }
    }

    /// Dossier de données : `~/Library/Application Support/MAiLS` (dans le conteneur de l'appli quand elle est sandboxée).
    static func makeDefault() throws -> AppModel {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("MAiLS", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let bundleID = Bundle.main.bundleIdentifier ?? "fr.stephan.mails"
        let model = AppModel(
            store: try MailStore(path: base.appendingPathComponent("mails.db").path),
            bodyCache: try BodyCache(path: base.appendingPathComponent("bodies.db").path),
            secrets: KeychainSecretStore(service: bundleID))
        model.dataFolder = base
        return model
    }

    // MARK: Signatures

    func openSignatures() {
        // La liste resterait sinon au clavier sous le module (E, #, M agiraient sur un message caché).
        NSApp.keyWindow?.makeFirstResponder(nil)
        NSApp.mainWindow?.makeFirstResponder(nil)
        showSignatures = true
    }

    func closeSignatures() {
        let signatures = signatures
        if signatures.isDirty { Task { await signatures.save() } }
        signatures.sheet = nil
        showSignatures = false
    }

    /// Les derniers messages envoyés, en texte, pour y repérer la signature. Lecture seule.
    /// `progress` reçoit (messages traités, messages à lire) avant la première lecture puis après chacune.
    func recentSentBodies(limit: Int, progress: (Int, Int) -> Void = { _, _ in }) async -> [String] {
        guard let session, let sent = folders.first(where: { $0.role == "sent" }) else { return [] }
        let recent = (try? await store.page(MessageQuery(folderID: sent.id), offset: 0, limit: limit)) ?? []
        var bodies: [String] = []
        var failures = 0
        progress(0, recent.count)
        for (index, message) in recent.enumerated() {
            guard !Task.isCancelled, failures < 3 else { break }
            defer { progress(index + 1, recent.count) }
            do {
                let bytes = try await session.messageBytes(folderID: sent.id, folderPath: sent.path, uidValidity: sent.uidValidity ?? 0, uid: message.uid)
                let body = await Task.detached(priority: .utility) {
                    let parsed = MIMEParser.parse(bytes)
                    return parsed.plainText.isEmpty ? HTMLText.convert(parsed.html).text : parsed.plainText
                }.value
                bodies.append(body)
            } catch {
                failures += 1
            }
        }
        return bodies
    }

    // MARK: Démarrage et comptes

    func start() async {
        guard !started else { return }
        started = true
        for dev in Self.developmentAccounts() {
            if let saved = try? await store.saveAccount(dev.config) { try? secrets.setPassword(dev.password, for: saved.secretKey) }
        }
        accounts = (try? await store.accounts()) ?? []
        guard let first = accounts.first else {
            showSetup = true
            return
        }
        accounts.forEach(attach)
        activate(first)
        await refreshAllFolders()
        agent.attach(self)
        Notifier.shared.attach(self)
        loadOutbox()
        observeStore()
        watchLater()
        if let pending = pendingMailto {
            pendingMailto = nil
            receive(pending.link, url: pending.url)
        }
    }

    /// Essais seulement : `MAILS_DEV_ACCOUNT` et `MAILS_DEV_ACCOUNT2` (`hôte:port:utilisateur:mot-de-passe`), honorés
    /// uniquement par la version de développement (identifiant `….dev`) et vers la boucle locale.
    private static func developmentAccounts() -> [(config: AccountConfig, password: String)] {
        guard Bundle.main.bundleIdentifier?.hasSuffix(".dev") == true else { return [] }
        return [("MAILS_DEV_ACCOUNT", "Dev", "essai@exemple.fr"), ("MAILS_DEV_ACCOUNT2", "Second", "second@exemple.fr")].compactMap {
            name, label, email in
            guard let raw = ProcessInfo.processInfo.environment[name] else { return nil }
            let parts = raw.split(separator: ":", maxSplits: 3).map(String.init)
            guard parts.count == 4, let port = UInt16(parts[1]), ["127.0.0.1", "localhost"].contains(parts[0]) else { return nil }
            var config = AccountConfig(label: label, host: parts[0], port: port, useTLS: false, username: parts[2])
            config.email = email
            return (config, parts[3])
        }
    }

    private func attach(_ config: AccountConfig) {
        guard let id = config.id else { return }
        observers[id]?.forEach { $0.cancel() }
        if let old = sessions[id] { Task { await old.stop() } }
        let session = AccountSession(config: config, accountID: id, store: store, secrets: secrets, bodyCache: bodyCache,
                                     describeError: { AccountSession.describeForUser($0) })
        sessions[id] = session
        observers[id] = [
            Task { [weak self] in
                for await state in await session.states() {
                    guard let self else { return }
                    self.apply(state, accountID: id)
                }
            },
            Task { [weak self] in
                for await message in await session.actionFailures() {
                    self?.showActionFailure(message)
                }
            },
        ]
        Task { await session.start() }
    }

    private func observeStore() {
        guard storeObserver == nil else { return }
        storeObserver = Task { [weak self] in
            guard let self else { return }
            await self.refreshFilterState()
            // Une synchro envoie des rafales : on les regroupe au lieu de tout relire à chaque écriture.
            for await folderID in self.store.changes() {
                self.changedFolders.insert(folderID)
                if self.changeFlush == nil { self.changeFlush = Task { [weak self] in await self?.flushChanges() } }
            }
        }
    }

    private func flushChanges() async {
        var first = true
        while !changedFolders.isEmpty {
            // Premier changement : presque aucune attente (un déplacement ou un classement doit se voir tout de suite) ;
            // les rafales d'une synchro suivantes sont regroupées.
            try? await Task.sleep(for: first ? .milliseconds(25) : .milliseconds(200))
            first = false
            let changed = changedFolders
            changedFolders = []
            // La liste d'abord : les compteurs des dossiers et les filtres (lectures sur tous les dossiers) viennent après.
            if changed.contains(where: { $0 == query?.folderID || query?.folderIDs?.contains($0) == true }) { listRevision += 1 }
            await refreshAllFolders()
            await refreshFilterState()
            if attachmentsShown { reloadAttachments() }
            if inMode { await reloadMode() }
        }
        changeFlush = nil
    }

    /// Fait d'un compte le compte courant : sa barre latérale, ses dossiers, ses commandes.
    private func activate(_ config: AccountConfig) {
        guard let id = config.id, account?.id != id else { return }
        account = config
        expandedPaths = Set(UserDefaults.standard.stringArray(forKey: Self.expandedKey(id)) ?? [])
        hideEmptyFolders = UserDefaults.standard.bool(forKey: Self.hideEmptyKey)
        folders = foldersByAccount[id] ?? []
        tree = FolderTree.build(folders) { [self] in displayName(for: $0) }
        smartFilter = nil
        filterDetail = nil
        Task { await refreshFilterState() }
    }

    func accountID(ofFolder id: Int64) -> Int64? {
        foldersByAccount.first { $0.value.contains { $0.id == id } }?.key
    }

    private func activate(folderID: Int64) {
        guard let owner = accountID(ofFolder: folderID), let config = accounts.first(where: { $0.id == owner }) else { return }
        activate(config)
    }

    /// Clic sur le nom d'un compte : sa réception.
    func selectAccount(_ config: AccountConfig) {
        activate(config)
        if let inbox = folders.first(where: { $0.role == "inbox" })?.id ?? folders.first?.id {
            selectFolder(inbox)
        } else {
            unified = nil
            selectedFolderID = nil
            query = nil
        }
    }

    private func apply(_ state: AccountSession.State, accountID: Int64) {
        states[accountID] = state
        switch state {
        case .online:
            Task { await Notifier.shared.check(accountID: accountID) }
        case .needsPassword, .authFailed:
            if !showSetup {
                editedAccount = accounts.first { $0.id == accountID }
                setupError = state == .needsPassword ? nil : L("status.authFailed")
                showSetup = true
            }
        default:
            break
        }
        if case .online = state { Task { await refreshAllFolders() } }
    }

    private static func precedes(
        _ a: (folder: FolderSummary, rank: Int, name: String), _ b: (folder: FolderSummary, rank: Int, name: String)
    ) -> Bool {
        a.rank != b.rank ? a.rank < b.rank : a.name.localizedStandardCompare(b.name) == .orderedAscending
    }

    private static let roleOrder: [String] = FolderRole.syncOrder.map(\.rawValue)

    /// Cinq principaux dans l'ordre habituel, puis les indésirables, puis les autres dossiers par nom.
    private static func rank(_ folder: FolderSummary) -> Int {
        if let role = folder.role, let i = roleOrder.firstIndex(of: role) { return i }
        return folder.role == "junk" ? roleOrder.count : roleOrder.count + 1
    }

    /// Vrai pour les cinq principaux (suivis en continu) ; les autres dossiers, indésirables compris, ne se synchronisent qu'à l'ouverture.
    static func isMainFolder(_ folder: FolderSummary) -> Bool { folder.role.map(roleOrder.contains) ?? false }

    /// Un clic ouvre (synchronise) le dossier tout de suite ; aux flèches, seulement si on s'y arrête (sinon chaque dossier survolé
    /// serait synchronisé en entier et retenu).
    private func openSelectedFolderIfNeeded() {
        openFolderTask?.cancel()
        openFolderTask = nil
        guard let folder = folders.first(where: { $0.id == selectedFolderID }), !Self.isMainFolder(folder) else { return }
        let path = folder.path
        if deferFolderOpen {
            openFolderTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled, let self, self.selectedFolder?.path == path else { return }
                await self.session?.openFolder(path: path)
            }
        } else {
            Task { await session?.openFolder(path: path) }
        }
    }

    func refreshAllFolders() async {
        for config in accounts {
            guard let id = config.id, let all = try? await store.folderSummaries(accountID: id) else { continue }
            // Noms décodés une fois par dossier, pas à chaque comparaison (environ 800 dossiers).
            let keyed: [(folder: FolderSummary, rank: Int, name: String)] = all.map { ($0, Self.rank($0), $0.displayPath) }
            let sorted: [FolderSummary] = keyed.sorted(by: Self.precedes).map(\.folder)
            if foldersByAccount[id] != sorted { foldersByAccount[id] = sorted }
        }
        DockBadge.show(accounts.compactMap { $0.id.flatMap { foldersByAccount[$0] } })
        guard let id = account?.id else { return }
        // Rien n'a changé : la barre latérale n'est ni reconstruite ni redessinée.
        if folders != foldersByAccount[id] ?? [] || tree.isEmpty {
            folders = foldersByAccount[id] ?? []
            tree = FolderTree.build(folders) { [self] in displayName(for: $0) }
        }
        if let unified {
            if query?.folderIDs != unifiedFolderIDs(unified) { rebuildQuery() }
        } else if box != nil || attachmentsShown || inMode {
            // Dans un mode, la sélection de la barre latérale ne doit pas refermer le message ouvert.
            return
        } else if selectedFolderID == nil || !folders.contains(where: { $0.id == selectedFolderID }) {
            selectedFolderID = folders.first(where: { $0.role == "inbox" })?.id ?? folders.first?.id
        }
    }

    private func unifiedFolderIDs(_ role: FolderRole) -> [Int64] {
        accounts.compactMap { config in config.id.flatMap { foldersByAccount[$0]?.first { $0.role == role.rawValue }?.id } }
    }

    func unifiedUnread(_ role: FolderRole) -> Int {
        foldersByAccount.values.reduce(0) { $0 + ($1.first { $0.role == role.rawValue }?.unreadCount ?? 0) }
    }

    /// Réception ou Envoyés de tous les comptes.
    func selectUnified(_ role: FolderRole) {
        leaveMode()
        box = nil
        compose.outboxShown = false
        attachmentsShown = false
        smartFilter = nil
        jumpText = ""
        clearSelection()
        unified = role
        selectedFolderID = nil
        rebuildQuery()
    }

    /// Dossier du message ouvert (dans une boîte commune, ce n'est pas la sélection de la barre latérale).
    var messageFolderID: Int64? { selectedMessage?.folderID ?? selectedFolderID }
    var messageFolder: FolderSummary? { folders.first { $0.id == messageFolderID } }

    // MARK: Arbre, épinglés, « Aller à un dossier »

    private static let hideEmptyKey = "hideEmptyFolders"
    private static func expandedKey(_ accountID: Int64) -> String { "expandedFolders.\(accountID)" }

    /// Dossiers fixes du haut : les cinq principaux puis les indésirables, dans l'ordre habituel.
    var mainFolders: [FolderSummary] { folders.filter { Self.isMainFolder($0) || $0.role == "junk" } }
    func mainFolders(of account: AccountConfig) -> [FolderSummary] {
        (account.id.flatMap { foldersByAccount[$0] } ?? []).filter { Self.isMainFolder($0) || $0.role == "junk" }
    }

    /// Couleur d'un compte (liseré de la boîte commune, barre latérale).
    func color(of account: AccountConfig) -> Color {
        let colors = [Theme.blue, Theme.red, Theme.orange, Theme.green, Theme.indigo, Theme.cyan]
        return colors[(accounts.firstIndex { $0.id == account.id } ?? 0) % colors.count]
    }

    var pinnedFolders: [FolderSummary] {
        folders.filter(\.pinned).sorted { $0.displayPath.localizedStandardCompare($1.displayPath) == .orderedAscending }
    }
    var treeRows: [FolderRow] {
        let keep = (selectedFolder.flatMap { $0.role == nil ? Set([$0.path]) : nil } ?? []).union(createdPaths)
        return FolderTree.rows(tree, expanded: expandedPaths, hideEmpty: hideEmptyFolders, keeping: keep)
    }
    var treeFolderCount: Int { folders.filter { $0.role == nil }.count }
    var jumpResults: [FolderSummary] {
        FolderTree.search(folders, query: jumpText) { [self] in displayName(for: $0) }
    }
    var isJumping: Bool { !jumpText.trimmingCharacters(in: .whitespaces).isEmpty }
    var selectedFolder: FolderSummary? { folders.first { $0.id == selectedFolderID } }

    func displayName(for folder: FolderSummary) -> String {
        if let role = folder.role { return L("folder.\(role)") }
        return FolderTree.breadcrumb(for: folder).last?.name ?? folder.displayPath
    }

    func folder(atPath path: String) -> FolderSummary? { folders.first { $0.path == path } }

    func toggleExpanded(_ path: String) {
        if expandedPaths.contains(path) { expandedPaths.remove(path) } else { expandedPaths.insert(path) }
        persistExpanded()
    }

    /// Déplie un niveau (après y avoir créé un dossier).
    func expand(_ path: String) {
        expandedPaths.insert(path)
        persistExpanded()
    }

    func collapseAll() {
        expandedPaths = []
        persistExpanded()
    }

    private func persistExpanded() {
        guard let id = account?.id else { return }
        UserDefaults.standard.set(Array(expandedPaths), forKey: Self.expandedKey(id))
    }

    /// Montre le dossier choisi : ses niveaux parents se déplient.
    private func expandAncestorsOfSelection() {
        guard let folder = selectedFolder, folder.role == nil else { return }
        let missing = FolderTree.ancestorPaths(of: folder).filter { !expandedPaths.contains($0) }
        guard !missing.isEmpty else { return }
        expandedPaths.formUnion(missing)
        persistExpanded()
    }

    /// Ouvre « Reportés » ou « À relancer » (tous les comptes).
    func selectAttachmentsBox() {
        leaveMode()
        compose.outboxShown = false
        smartFilter = nil
        unified = nil
        box = nil
        jumpText = ""
        selectedFolderID = nil
        clearSelection()
        query = nil
        attachmentsShown = true
    }

    func selectBox(_ next: MessageQuery.Box) {
        leaveMode()
        compose.outboxShown = false
        attachmentsShown = false
        smartFilter = nil
        unified = nil
        jumpText = ""
        clearSelection()
        box = next
        selectedFolderID = nil
        rebuildQuery()
    }

    func reloadList() { listRevision += 1 }

    /// Retour d'un mode : la liste reprend son dossier, sans choisir un message à notre place.
    func returnToList() {
        advanceSelection = false
        if unified == nil, box == nil, !attachmentsShown, !folders.contains(where: { $0.id == selectedFolderID }) {
            selectedFolderID = folders.first(where: { $0.role == "inbox" })?.id ?? folders.first?.id
        }
        rebuildQuery()
    }

    func releaseKeyboard() {
        NSApp.mainWindow?.makeFirstResponder(nil)
    }

    /// Le message choisi quitte la liste affichée : celui qui prend sa place s'ouvre.
    func advanceAndReload() {
        advanceSelection = true
        clearSelection()
        if inMode { Task { await reloadMode() } } else { reloadList() }
    }

    func openPalette(_ text: String = "") {
        guard !showSignatures, !compose.isOpen, !accounts.isEmpty else { return }
        // Dans le Tableau, ⌘K filtre les cartes.
        if modes.current == .board, text.isEmpty { modes.focusFilterTick += 1; return }
        paletteQuery = text
        showPalette = true
    }

    func selectFolder(_ id: Int64) {
        leaveMode()
        compose.outboxShown = false
        attachmentsShown = false
        activate(folderID: id)
        let leavingUnified = unified != nil || box != nil
        box = nil
        unified = nil
        let leavingFilter = smartFilter != nil
        smartFilter = nil
        if selectedFolderID != id { selectedFolderID = id } else if leavingFilter || leavingUnified { clearSelection(); rebuildQuery() }
        jumpText = ""
    }

    /// Ouvre la vue « Publicités » ou « Suspects ».
    func selectFilter(_ verdict: Verdict) {
        leaveMode()
        guard let inbox = folders.first(where: { $0.role == "inbox" })?.id else { return }
        compose.outboxShown = false
        attachmentsShown = false
        unified = nil
        box = nil
        smartFilter = verdict
        if selectedFolderID != inbox { selectedFolderID = inbox } else { clearSelection(); rebuildQuery() }
        jumpText = ""
    }

    func togglePin(_ folder: FolderSummary) {
        let pinned = !folder.pinned
        Task { try? await store.setPinned(folderID: folder.id, pinned: pinned) }
    }

    func toggleSidebar() {
        sidebarHidden.toggle()
        UserDefaults.standard.set(sidebarHidden, forKey: "sidebarHidden")
    }

    /// ⌘J montre d'abord la barre latérale si elle est masquée : le champ y vit.
    func focusJump() {
        leaveMode()
        if sidebarHidden { toggleSidebar() }
        focusJumpTick += 1
    }

    func moveJumpSelection(_ delta: Int) {
        let n = jumpResults.count
        guard n > 0 else { return }
        jumpIndex = min(max(jumpIndex + delta, 0), n - 1)
    }

    /// Entrée dans « Aller à un dossier » : ouvre le résultat choisi.
    func openJumpSelection() {
        let results = jumpResults
        guard results.indices.contains(jumpIndex) else { return }
        selectFolder(results[jumpIndex].id)
    }

    // MARK: Clavier dans la barre latérale

    /// Une ligne de la barre latérale atteignable aux flèches : `key` identifie la ligne (« m: » principal, « t: » arbre),
    /// `folderID` est nil pour un niveau qui n'est pas un dossier (on le saute).
    private struct NavigationItem {
        let key: String
        let folderID: Int64?
    }

    /// Lignes dans l'ordre affiché : principaux puis arbre. Par ligne, pas par dossier : aucune ligne n'est confondue avec une autre.
    /// Dans l'ordre des sections de la barre ; une section repliée est sautée.
    private var navigationItems: [NavigationItem] {
        let layout = SidebarLayout.shared
        return layout.order.filter { !layout.isCollapsed($0) }.flatMap { section -> [NavigationItem] in
            switch section {
            case .boxes: mainFolders.map { NavigationItem(key: "m:\($0.id)", folderID: $0.id) }
            case .folders: treeRows.map { NavigationItem(key: "t:\($0.id)", folderID: $0.folder?.id) }
            default: []
            }
        }
    }

    /// Sélection au clavier : le dossier n'est ouvert (synchronisé) que si on s'y arrête.
    private func selectFromKeyboard(_ id: Int64) {
        deferFolderOpen = true
        selectFolder(id)
        deferFolderOpen = false
    }

    func moveSelection(_ delta: Int) {
        let items = navigationItems
        guard !items.isEmpty else { return }
        var start: Int?
        if let current = selectedFolder {
            let key = current.role == nil ? "t:\(current.path)" : "m:\(current.id)"
            start = items.firstIndex { $0.key == key }
            if start == nil {
                // Le dossier ouvert est caché (parent replié) : on part de la ligne visible de son plus proche parent.
                for path in FolderTree.ancestorPaths(of: current).reversed() {
                    if let i = items.firstIndex(where: { $0.key == "t:\(path)" }) { start = i; break }
                }
            }
        }
        var i = start ?? (delta > 0 ? -1 : items.count)
        repeat { i += delta } while items.indices.contains(i) && items[i].folderID == nil
        guard items.indices.contains(i), let id = items[i].folderID else { return }  // au bout de la liste : on reste
        selectFromKeyboard(id)
    }

    /// Flèche droite : déplie, ou descend sur le premier sous-dossier (un niveau qui n'est pas un dossier se déplie d'abord).
    /// Sans effet sur un dossier principal de la liste fixe.
    func expandOrDescend() {
        guard let current = selectedFolder, current.role == nil else { return }
        let rows = treeRows
        guard let index = rows.firstIndex(where: { $0.id == current.path }), rows[index].hasChildren else { return }
        let row = rows[index]
        if !row.isExpanded { toggleExpanded(row.id); return }
        for next in rows[(index + 1)...] {
            guard next.depth > row.depth else { return }
            if let id = next.folder?.id { selectFromKeyboard(id); return }
            if next.hasChildren && !next.isExpanded { toggleExpanded(next.id); return }
        }
    }

    /// Flèche gauche : replie, ou remonte sur le dossier parent.
    func collapseOrAscend() {
        guard let current = selectedFolder, current.role == nil, let row = treeRows.first(where: { $0.id == current.path }) else { return }
        if row.isExpanded { toggleExpanded(row.id); return }
        // Le plus proche parent qui est un dossier (les niveaux que le serveur ne liste pas sont sautés).
        for path in FolderTree.ancestorPaths(of: current).reversed() {
            if let parent = folder(atPath: path) { selectFromKeyboard(parent.id); return }
        }
    }

    private func rebuildQuery() {
        let parsed = SearchQuery.parse(searchText)
        if let box {
            var next = MessageQuery(box: box)
            next.search = parsed.isEmpty ? nil : parsed
            query = next
            listRevision += 1
            return
        }
        if let unified {
            var next = MessageQuery(folderIDs: unifiedFolderIDs(unified), search: parsed.isEmpty ? nil : parsed)
            next.grouped = groupThreads
            query = next
            listRevision += 1
            return
        }
        guard let folderID = selectedFolderID else { query = nil; return }
        var next = MessageQuery(folderID: folderID, search: parsed.isEmpty ? nil : parsed, filter: smartFilter)
        next.grouped = groupThreads
        query = next
        listRevision += 1
    }

    // MARK: Actions

    func setListCount(_ n: Int) { if n != listCount { listCount = n } }
    func refresh() { for session in sessions.values { Task { await session.refresh() } } }
    func focusSearch() { leaveMode(); focusSearchTick += 1 }

    /// Ajoute un compte, ou met à jour celui qui a le même serveur et le même identifiant. La connexion est vérifiée avant.
    func saveAccount(_ config: AccountConfig, password: String) async {
        do {
            if !config.endpoint.host.isEmpty, config.useTLS {
                try await IMAPSession.withSession(endpoint: config.endpoint) { session in
                    try await session.login(username: config.username, password: password)
                }
            }
        } catch {
            setupError = L("setup.error.connection", AccountSession.describeForUser(error))
            return
        }
        do {
            let saved = try await store.saveAccount(config)
            try secrets.setPassword(password, for: saved.secretKey)
            setupError = nil
            showSetup = false
            editedAccount = nil
            let known = accounts.contains { $0.id == saved.id }
            accounts = try await store.accounts()
            if known, let id = saved.id, let session = sessions[id] {
                await session.credentialsDidChange()
                return
            }
            attach(saved)
            activate(saved)
            unified = nil
            box = nil
            selectedFolderID = nil
            await refreshAllFolders()
            observeStore()
            if accounts.count == 1 { agent.attach(self) }
        } catch {
            setupError = L("setup.error.keychain")
        }
    }

    /// Retire un compte de MAiLS, le compte courant par défaut (le serveur n'est pas touché).
    func removeAccount(_ target: AccountConfig? = nil) async {
        guard let account = target ?? self.account, let id = account.id else { return }
        let isCurrent = id == self.account?.id
        observers[id]?.forEach { $0.cancel() }
        observers[id] = nil
        // L'accès de l'agent est lié au premier compte : on ne le coupe que si c'est lui qui part.
        if id == agentAccountID { agent.revoke() }
        agent.detach()
        if isCurrent {
            stopPrelearning()
            sorting.moved = nil
        }
        await sessions[id]?.stop()
        sessions[id] = nil
        states[id] = nil
        foldersByAccount[id] = nil
        try? secrets.deletePassword(for: account.secretKey)
        try? await store.deleteAccount(id: id)
        try? await bodyCache.clear()
        removeFromOutbox(accountKey: account.secretKey)
        accounts.removeAll { $0.id == id }
        guard isCurrent else {
            // Un autre compte reste affiché : on rafraîchit seulement les boîtes communes et la pastille du Dock.
            if compose.draft?.accountKey == account.secretKey { compose.draft = nil }
            DockBadge.show(accounts.compactMap { $0.id.flatMap { foldersByAccount[$0] } })
            reloadList()
            agent.attach(self)
            return
        }
        compose.draft = nil
        self.account = nil
        folders = []
        tree = []
        expandedPaths = []
        query = nil
        reader = .none
        selectedUID = nil
        selectedMessage = nil
        undoableMoves = []
        unified = nil
        box = nil
        selectedFolderID = nil
        smartFilter = nil
        filterDetail = nil
        blockRequest = nil
        filterStats = FilterStats()
        if let next = accounts.first {
            activate(next)
            await refreshAllFolders()
            agent.attach(self)
        } else {
            DockBadge.show([])
            showSetup = true
        }
    }

    // MARK: Actions sur le message choisi

    /// L'agent ne voit qu'un compte, toujours le même : le premier ajouté.
    var agentAccountID: Int64? { accounts.first?.id }
    var agentSession: AccountSession? { agentAccountID.flatMap { sessions[$0] } }

    private func folder(role: String) -> FolderSummary? { folders.first { $0.role == role } }

    /// Vrai si le message choisi peut aller dans le dossier de ce rôle (il existe et on n'y est pas déjà).
    func canMove(toRole role: String) -> Bool {
        // Dans la Corbeille et les Indésirables, « Corbeille » veut dire supprimer pour de bon (après confirmation).
        if role == "trash", canDeleteForever { return true }
        if hasBulk { return canMoveBulk(toRole: role) }
        guard !showSignatures, selectedMessage != nil, let target = folder(role: role), let current = messageFolder else { return false }
        // « Replacer dans la Réception » n'a de sens que depuis l'archive, la corbeille ou les indésirables.
        if role == "inbox" { return ["archive", "trash", "junk"].contains(current.role) }
        return target.id != current.id
    }

    func move(toRole role: String) {
        // Dans le Flux, le menu et ses raccourcis comptent comme les boutons de la carte.
        if modes.current == .flux, role == "archive" || role == "trash" { return fluxMove(role: role) }
        if role == "trash", canDeleteForever { return askDeleteForever() }
        if hasBulk { return moveBulk(toRole: role) }
        guard canMove(toRole: role), let session, let target = folder(role: role), let folderID = messageFolderID,
              let uid = selectedMessage?.uid
        else { return }
        let row = selectedMessage
        if role == "inbox", let row { trustRestored([row], from: folderID) }
        Sounds.play(role == "trash" || role == "junk" ? .trash : role == "archive" ? .archive : .move)
        advanceSelection = true
        clearSelection()
        Task {
            let uids = await rowUIDs(row, folderID: folderID, uid: uid)
            guard let ids = try? await session.perform(.move(to: target.path), folderID: folderID, uids: uids, delay: Self.undoDelay),
                  !ids.isEmpty
            else { return }
            undoableMoves.append(ids)
            try? await Task.sleep(for: Self.undoDelay)
            undoableMoves.removeAll { $0 == ids }
        }
    }

    /// Action demandée par un agent, déjà autorisée. Un déplacement reste annulable comme ceux de l'utilisateur.
    func performForAgent(_ action: MailAction, folderID: Int64, uids: [UInt32]) async throws -> Int {
        guard let session = agentAccountID.flatMap({ sessions[$0] }) else { throw CancellationError() }
        var delay = Duration.zero
        if case .move = action { delay = Self.undoDelay }
        let ids = try await session.perform(action, folderID: folderID, uids: uids, delay: delay)
        if delay != .zero, !ids.isEmpty {
            undoableMoves.append(ids)
            Task {
                try? await Task.sleep(for: Self.undoDelay)
                undoableMoves.removeAll { $0 == ids }
            }
        }
        return ids.count
    }

    /// Retient des déplacements pour l'annulation, le temps qu'ils partent au serveur.
    func keepUndoable(_ ids: [Int64]) async {
        guard !ids.isEmpty else { return }
        undoableMoves.append(ids)
        try? await Task.sleep(for: Self.undoDelay)
        undoableMoves.removeAll { $0 == ids }
    }

    func undoMove() {
        guard let session, let ids = undoableMoves.popLast() else { return }
        Sounds.play(.undo)
        if sorting.moved?.ids == ids { sorting.moved = nil }
        let lesson = lessons.removeValue(forKey: ids), accountID = account?.id
        Task {
            if let count = try? await session.undo(ids), count > 0, let lesson, let accountID {
                try? await store.learnMove(lesson.sample, to: lesson.folder, accountID: accountID, sign: -1)
            }
        }
    }

    /// Range le message choisi dans un dossier ; MAiLS retient ce choix. Annulable comme les autres déplacements.
    func move(to target: FolderSummary) {
        guard !showSignatures, let session, let folderID = messageFolderID, target.id != folderID, let uid = selectedMessage?.uid,
              let accountID = account?.id
        else { return }
        let sample = try? store.sortSample(folderID: folderID, uid: uid)
        let name = shortName(target)
        let row = selectedMessage
        Sounds.play(.move)
        advanceSelection = true
        clearSelection()
        Task {
            let uids = await rowUIDs(row, folderID: folderID, uid: uid)
            guard let ids = try? await session.perform(.move(to: target.path), folderID: folderID, uids: uids, delay: Self.undoDelay),
                  !ids.isEmpty
            else { return }
            undoableMoves.append(ids)
            sorting.moved = SortingState.Moved(name: name, ids: ids)
            if sorting.enabled, sorting.proposes(target), let sample {
                try? await store.learnMove(sample, to: target.path, accountID: accountID)
                lessons[ids] = (sample, target.path)
            }
            try? await Task.sleep(for: Self.undoDelay)
            undoableMoves.removeAll { $0 == ids }
            lessons.removeValue(forKey: ids)
            if sorting.moved?.ids == ids { sorting.moved = nil }
        }
    }

    /// Rend vrai une seule fois après un déplacement (lu par la liste quand elle se recharge).
    func takeAdvanceSelection() -> Bool {
        defer { advanceSelection = false }
        return advanceSelection
    }

    var selectedIsRead: Bool { hasBulk ? bulkIsRead : selectedMessage?.flags.contains(.seen) ?? false }

    func toggleRead() {
        if hasBulk { return toggleReadBulk() }
        guard let session, let folderID = messageFolderID, var message = selectedMessage else { return }
        let read = !message.flags.contains(.seen)
        if read { message.flags.insert(.seen) } else { message.flags.remove(.seen) }
        selectedMessage = message
        let uid = message.uid, row = message
        Task {
            let uids = await rowUIDs(row, folderID: folderID, uid: uid)
            try? await session.perform(.seen(read), folderID: folderID, uids: uids)
        }
    }

    /// Les drapeaux de la ligne choisie changent ici, avant la réponse du serveur.
    func updateSelectedFlags(_ flags: MessageFlags) {
        guard var message = selectedMessage else { return }
        message.flags = flags
        selectedMessage = message
    }

    /// Le serveur a refusé : l'action est déjà défaite, on le dit sur la fenêtre.
    private func showActionFailure(_ detail: String) {
        Sounds.play(.error)
        actionFailure = detail
    }

    // MARK: Conversations

    /// Une ligne regroupée vaut pour tous les messages de la conversation dans son dossier.
    func rowUIDs(_ row: MessageSummary?, folderID: Int64, uid: UInt32) async -> [UInt32] {
        guard query?.grouped == true, query?.filter == nil, query?.search == nil,
              let row, row.threadCount > 1, let thread = row.threadID,
              let uids = try? await store.threadUIDs(thread, folderID: folderID), !uids.isEmpty else { return [uid] }
        return uids
    }

    private func loadConversation(_ summary: MessageSummary, folderID: Int64) async {
        conversation = []
        conversationTexts = [:]
        guard groupThreads, let thread = summary.threadID, let accountID = account?.id,
              let all = try? await store.thread(thread, accountID: accountID, folderID: folderID), all.count > 1,
              selectedUID == summary.uid else { return }
        conversation = all
        // Les derniers messages précédents, pour leur première ligne ; la lecture ne les marque pas comme lus.
        for one in all.filter({ !($0.folderID == folderID && $0.uid == summary.uid) }).suffix(6) {
            await loadText(one)
            if selectedUID != summary.uid { return }
        }
    }

    func loadText(_ one: ThreadMessage) async {
        guard conversationTexts[one.id] == nil, let session else { return }
        let opened = selectedUID
        guard let bytes = try? await session.messageBytes(folderID: one.folderID, folderPath: one.folderPath,
                                                          uidValidity: one.uidValidity ?? 0, uid: one.uid) else { return }
        let text = await Task.detached(priority: .utility) { ReadableMessage.make(from: bytes).readingText }.value
        if selectedUID == opened { conversationTexts[one.id] = text }
    }

    // MARK: Lecture d'un message

    func open(_ summary: MessageSummary) {
        bulk = []
        guard selectedUID != summary.uid || selectedMessage?.folderID != summary.folderID || reader.isNone else { return }
        if let folderID = summary.folderID { activate(folderID: folderID) }
        selectedUID = summary.uid
        selectedMessage = summary
        reader = .loading
        loadingRemoteImages = false
        filterDetail = nil
        resetInsights()
        unsubscribedDate = nil
        openTask?.cancel()
        guard let session, let folderID = summary.folderID ?? selectedFolderID, let folder = folders.first(where: { $0.id == folderID }) else { return }
        let uid = summary.uid
        Task { await loadConversation(summary, folderID: folderID) }
        openTask = Task { [weak self] in
            do {
                let bytes = try await session.messageBytes(folderID: folderID, folderPath: folder.path, uidValidity: folder.uidValidity ?? 0, uid: uid)
                // Analyse (MIME, HTML) hors du fil principal.
                let readable = await Task.detached(priority: .userInitiated) { ReadableMessage.make(from: bytes) }.value
                guard let self, !Task.isCancelled, self.selectedUID == uid, self.messageFolderID == folderID else { return }
                self.reader = .ready(readable, summary)
                // Comme dans Apple Mail : un message ouvert est lu (M le remet en non lu).
                if !summary.flags.contains(.seen), !self.hasBulk, self.selectedMessage?.uid == uid { self.toggleRead() }
                self.prepareInsights(readable, uid: uid)
                if summary.preview == nil, let preview = MessagePreview.clean(readable.readingText) {
                    try? await self.store.savePreviewIfMissing(folderID: folderID, uid: uid, preview: preview)
                }
                await self.examine(readable, folderID: folderID, uid: uid)
            } catch is CancellationError {
                return
            } catch {
                guard let self, self.selectedUID == uid else { return }
                self.reader = .failed(AccountSession.describeForUser(error))
            }
        }
    }

    /// Télécharge d'avance, un à un et en basse priorité, les messages voisins de celui qu'on lit : le suivant s'ouvre
    /// alors aussitôt (le cache des corps les garde). Un nouveau choix annule ce qui reste.
    func prefetch(_ summaries: [MessageSummary]) {
        prefetchTask?.cancel()
        let fallback = selectedFolderID
        prefetchTask = Task(priority: .utility) { [weak self] in
            // Laisse d'abord le message choisi arriver.
            try? await Task.sleep(for: .milliseconds(250))
            for summary in summaries {
                guard let self, !Task.isCancelled, let folderID = summary.folderID ?? fallback else { return }
                _ = try? await self.raw(folderID: folderID, uid: summary.uid)
            }
        }
    }

    /// Affiche les images distantes du message ouvert : MAiLS les télécharge, puis refait la page avec elles intégrées.
    func showRemoteImages() {
        guard case .ready(let message, let summary) = reader, !message.remoteImages.isEmpty, !loadingRemoteImages,
              let session, let folderID = summary.folderID ?? messageFolderID, let folder = folders.first(where: { $0.id == folderID })
        else { return }
        loadingRemoteImages = true
        let uid = summary.uid
        Task { [weak self] in
            defer { self?.loadingRemoteImages = false }
            guard let bytes = try? await session.messageBytes(
                folderID: folderID, folderPath: folder.path, uidValidity: folder.uidValidity ?? 0, uid: uid)
            else { return }
            let images = await RemoteImages.load(message.remoteImages)
            let readable = await Task.detached(priority: .userInitiated) { ReadableMessage.make(from: bytes, remoteImages: images) }.value
            guard let self, self.selectedUID == uid, self.messageFolderID == folderID, case .ready = self.reader else { return }
            self.reader = .ready(readable, summary)
        }
    }

    func clearSelection() {
        bulk = []
        conversation = []
        conversationTexts = [:]
        selectedMessage = nil
        selectedUID = nil
        reader = .none
        filterDetail = nil
        openTask?.cancel()
    }

    /// Après un classement dans une vue filtrée, la liste passe au message suivant.
    func advanceAfterJudging(leavingFolder: Bool = false) {
        guard smartFilter != nil || leavingFolder else { return }
        advanceSelection = true
        clearSelection()
    }
}

extension AppModel.ReaderState {
    var isNone: Bool { if case .none = self { true } else { false } }
}

extension AccountSession {
    nonisolated static func describeForUser(_ error: Error) -> String {
        guard let e = error as? MoteurError else { return error.localizedDescription }
        // Le moteur (MAiLSCore) reste sans interface : le texte visible est composé ici, dans la langue de l'utilisateur.
        switch e {
        case .plaintextLoginRefused(let host): return L("err.plaintext", host)
        case .authenticationFailed(let t): return L("err.auth", t)
        case .commandFailed(let t): return L("err.command", t)
        case .protocolViolation(let t): return L("err.protocol", t)
        case .messageTooLarge(let limit): return L("err.toolarge", limit)
        case .offline: return L("err.offline")
        case .timedOut: return L("err.timeout")
        case .unsafeMove: return L("err.unsafeMove")
        }
    }
}

