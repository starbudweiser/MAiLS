import AppKit
import MAiLSCore
import Observation
import Security

/// Accès d'un agent par MCP : droits, clé (au Trousseau), serveur local, journal et demandes à confirmer.
@MainActor
@Observable
final class AgentModel {
    private static let defaultsKey = "agentPermissions"
    private static let tokenKey = "agent-token"

    var permissions: AgentPermissions {
        didSet {
            guard permissions != oldValue else { return }
            UserDefaults.standard.set(try? JSONEncoder().encode(permissions), forKey: Self.defaultsKey)
            if permissions.enabled != oldValue.enabled { restart() }
            if !permissions.enabled || !permissions.organize { answer(false) }
            if !permissions.enabled || !permissions.read { shared = [] }
        }
    }
    private(set) var journal: [AgentEvent] = []
    private(set) var pending: AgentEvent?
    /// Messages partagés en lecture par clic droit : gardés en mémoire seulement, vidés à la fermeture et à la coupure de l'accès.
    private(set) var shared: [MessageSummary] = []
    private(set) var error: String?
    private(set) var token = ""
    /// Ce qui vient d'être fait sur la clé, affiché quelques secondes sous ses boutons.
    private(set) var notice: String?
    @ObservationIgnored private var lastBadKey = Date.distantPast
    @ObservationIgnored private var continuation: CheckedContinuation<Bool, Never>?
    @ObservationIgnored private var server: AgentServer?
    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private let secrets: any SecretStore

    init(secrets: any SecretStore) {
        self.secrets = secrets
        permissions = UserDefaults.standard.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode(AgentPermissions.self, from: $0) } ?? AgentPermissions()
    }

    /// La version de développement écoute à côté : la version installée garde son port pendant les essais.
    static let port: UInt16 = Bundle.main.bundleIdentifier?.hasSuffix(".dev") == true ? AgentServer.defaultPort + 1 : AgentServer.defaultPort

    var command: String {
        "claude mcp add --transport http mails http://127.0.0.1:\(Self.port)/mcp --header \"Authorization: Bearer \(token)\""
    }

    func attach(_ app: AppModel) {
        self.app = app
        restart()
    }

    func detach() {
        answer(false)
        server?.stop()
        server = nil
        app = nil
    }

    private func restart() {
        server?.stop()
        server = nil
        error = nil
        guard permissions.enabled else {
            answer(false)
            return
        }
        // La clé existe dès que l'accès est permis, même avant qu'un compte soit prêt : on peut déjà la coller ailleurs.
        do { token = try secrets.password(for: Self.tokenKey) ?? newToken() } catch { self.error = error.localizedDescription; return }
        guard let app, let accountID = app.agentAccountID else {
            answer(false)
            return
        }
        do {
            let mailbox = AgentMail(store: app.store, accountID: accountID, host: host(for: app))
            let new = AgentServer(port: Self.port, token: token, mailbox: mailbox)
            try new.start(failed: { [weak self] reason in Task { @MainActor in self?.error = reason } },
                          badKey: { [weak self] in Task { @MainActor in self?.recordBadKey() } })
            server = new
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func newToken() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else { throw SecretStoreError.keychain(status) }
        let made = bytes.map { String(format: "%02x", $0) }.joined()
        try secrets.setPassword(made, for: Self.tokenKey)
        return made
    }

    /// L'ancienne clé cesse aussitôt de fonctionner.
    func renewKey() {
        do {
            token = try newToken()
            restart()
            copy(token)
            show(L("agent.key.renewed"))
        } catch {
            self.error = error.localizedDescription
        }
    }

    func revoke() {
        permissions = AgentPermissions()
        try? secrets.deletePassword(for: Self.tokenKey)
        token = ""
        journal = []
        shared = []
        show(L("agent.revoke.done"))
    }

    static let maxShared = 50

    /// Le menu n'apparaît que si l'accès est permis, en lecture, et prêt.
    var canShare: Bool { permissions.enabled && permissions.read && server != nil }

    func isShared(_ message: MessageSummary) -> Bool { shared.contains { $0.folderID == message.folderID && $0.uid == message.uid } }

    func share(_ messages: [MessageSummary]) {
        for message in messages where !isShared(message) { shared.append(message) }
        if shared.count > Self.maxShared { shared.removeFirst(shared.count - Self.maxShared) }
        // L'agent de la session ouverte (Claude Code, Antigravity, Gemini…) lit à la demande : la consigne est prête à coller.
        copy(L("agent.share.prompt"))
    }

    func unshare(_ messages: [MessageSummary]) {
        shared.removeAll { one in messages.contains { $0.folderID == one.folderID && $0.uid == one.uid } }
    }

    func unshareAll() { shared = [] }

    func copyCommand() {
        copy(command)
        show(L("agent.command.copied"))
    }

    func copyKey() {
        guard !token.isEmpty else { return }
        copy(token)
        show(L("agent.key.copied"))
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func show(_ text: String) {
        notice = text
        Task {
            try? await Task.sleep(for: .seconds(6))
            if notice == text { notice = nil }
        }
    }

    /// Un logiciel s'est présenté avec une autre clé : on le note (une fois toutes les dix secondes au plus).
    private func recordBadKey() {
        guard Date().timeIntervalSince(lastBadKey) > 10 else { return }
        lastBadKey = Date()
        var event = AgentEvent(kind: .connect)
        event.outcome = .badKey
        record(event)
    }

    private func host(for app: AppModel) -> AgentMail.Host {
        AgentMail.Host(
            permissions: { [weak self] in await self?.permissions ?? AgentPermissions() },
            bytes: { [weak app] folder, uid in
                guard let session = await app?.agentSession else { throw CancellationError() }
                return try await session.messageBytes(folderID: folder.id, folderPath: folder.path, uidValidity: folder.uidValidity ?? 0, uid: uid)
            },
            perform: { [weak app] action, folderID, uids in
                guard let app else { throw CancellationError() }
                return try await app.performForAgent(action, folderID: folderID, uids: uids)
            },
            confirm: { [weak self] event in await self?.ask(event) ?? false },
            log: { [weak self] event in await self?.record(event) },
            selection: { [weak app] in await app?.selectedMessage },
            shared: { [weak self] in await self?.shared ?? [] })
    }

    private func record(_ event: AgentEvent) {
        journal.insert(event, at: 0)
        if journal.count > 20 { journal.removeLast(journal.count - 20) }
    }

    /// Une demande à la fois ; sans réponse en une minute, c'est non. MAiLS ne passe pas devant le travail en cours.
    private func ask(_ event: AgentEvent) async -> Bool {
        guard continuation == nil else { return false }
        NSApp.requestUserAttention(.informationalRequest)
        return await withCheckedContinuation { next in
            continuation = next
            pending = event
            Task {
                try? await Task.sleep(for: .seconds(60))
                if pending?.id == event.id { answer(false) }
            }
        }
    }

    func answer(_ accepted: Bool) {
        let waiting = continuation
        continuation = nil
        pending = nil
        waiting?.resume(returning: accepted)
    }
}

extension AgentEvent {
    var title: String {
        switch kind {
        case .listFolders: L("agent.event.listFolders")
        case .listMessages: L("agent.event.listMessages", detail)
        case .search: L("agent.event.search", detail)
        case .readMessage: L("agent.event.read", detail)
        case .markRead: L("agent.event.markRead", count, detail)
        case .markUnread: L("agent.event.markUnread", count, detail)
        case .archive: L("agent.event.archive", count, detail)
        case .trash: L("agent.event.trash", count, detail)
        case .move: L("agent.event.move", count, detail)
        case .connect: L("agent.event.connect")
        }
    }
}
