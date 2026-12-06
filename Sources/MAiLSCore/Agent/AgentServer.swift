import Foundation
import Network
import Synchronization

/// Une requête HTTP complète, telle que reçue.
struct AgentHTTPRequest {
    var method: String
    var path: String
    var headers: [String: String]
    var body: Data

    static let maxHeader = 16_384
    static let maxBody = 1_048_576

    enum Parse { case incomplete, invalid, complete(AgentHTTPRequest) }

    static func parse(_ data: Data) -> Parse {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return data.count > maxHeader ? .invalid : .incomplete }
        guard end.lowerBound - data.startIndex <= maxHeader, let head = String(data: data[data.startIndex..<end.lowerBound], encoding: .utf8) else { return .invalid }
        var lines = head.components(separatedBy: "\r\n")
        let first = lines.removeFirst().split(separator: " ")
        guard first.count == 3 else { return .invalid }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { return .invalid }
            let name = line[..<colon].lowercased()
            guard headers[name] == nil || name != "content-length" && name != "host" && name != "authorization" else { return .invalid }
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        guard headers["transfer-encoding"] == nil else { return .invalid }
        let length = headers["content-length"].map { Int($0) ?? -1 } ?? 0
        guard (0...maxBody).contains(length) else { return .invalid }
        let body = data[end.upperBound...]
        guard body.count >= length else { return .incomplete }
        return .complete(AgentHTTPRequest(method: String(first[0]), path: String(first[1]), headers: headers, body: Data(body.prefix(length))))
    }

    /// Contrôles d'accès. `nil` : la requête passe ; sinon le code à répondre.
    func rejection(port: UInt16, token: String) -> Int? {
        // Une page web ne doit pas pouvoir atteindre MAiLS (rebinding DNS compris) : hôte local exact, aucune origine.
        guard let host = headers["host"], host == "127.0.0.1:\(port)" || host == "localhost:\(port)" else { return 403 }
        guard headers["origin"] == nil else { return 403 }
        let given = Array((headers["authorization"] ?? "").utf8), wanted = Array("Bearer \(token)".utf8)
        var difference = given.count ^ wanted.count
        for (i, byte) in wanted.enumerated() { difference |= Int(byte ^ (i < given.count ? given[i] : 0)) }
        guard difference == 0, !token.isEmpty else { return 401 }
        guard path == "/mcp" else { return 404 }
        guard method == "POST" else { return 405 }
        return nil
    }
}

/// Serveur MCP sur la boucle locale seulement, ouvert tant que MAiLS tourne et que l'utilisateur le permet.
public final class AgentServer: Sendable {
    public static let defaultPort: UInt16 = 47600

    public let port: UInt16
    private let token: String
    private let rpc: AgentRPC
    private let queue = DispatchQueue(label: "mails.agent")
    private let listener = Mutex<NWListener?>(nil)
    private let open = Mutex(0)
    private let rejected = Mutex<(@Sendable () -> Void)?>(nil)

    public init(port: UInt16 = AgentServer.defaultPort, token: String, mailbox: any AgentMailbox) {
        self.port = port
        self.token = token
        rpc = AgentRPC(mailbox: mailbox)
    }

    /// `failed` est appelé si le port ne peut pas être ouvert ; `badKey` quand un logiciel se présente avec une mauvaise clé.
    public func start(failed: @escaping @Sendable (String) -> Void, badKey: (@Sendable () -> Void)? = nil) throws {
        rejected.withLock { $0 = badKey }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port) ?? .any)
        parameters.acceptLocalOnly = true
        parameters.allowLocalEndpointReuse = true
        let new = try NWListener(using: parameters)
        new.stateUpdateHandler = { state in
            if case .failed(let error) = state { failed(error.localizedDescription) }
        }
        new.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        listener.withLock { $0 = new }
        new.start(queue: queue)
    }

    public func stop() {
        listener.withLock {
            $0?.cancel()
            $0 = nil
        }
    }

    private func accept(_ connection: NWConnection) {
        guard open.withLock({ count in
            guard count < 8 else { return false }
            count += 1
            return true
        }) else { return connection.cancel() }
        let closed = Mutex(false)
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .cancelled, .failed:
                let first = closed.withLock { done in
                    defer { done = true }
                    return !done
                }
                if first { self?.open.withLock { $0 -= 1 } }
            default: break
            }
        }
        connection.start(queue: queue)
        // Une requête qui n'arrive pas en entier est abandonnée.
        let deadline = DispatchWorkItem { connection.cancel() }
        queue.asyncAfter(deadline: .now() + 10, execute: deadline)
        nonisolated(unsafe) let timer = deadline
        receive(connection, Data()) { timer.cancel() }
    }

    private func receive(_ connection: NWConnection, _ buffer: Data, complete: @escaping @Sendable () -> Void) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, ended, error in
            guard let self else { return connection.cancel() }
            let all = buffer + (data ?? Data())
            switch AgentHTTPRequest.parse(all) {
            case .incomplete where !ended && error == nil: self.receive(connection, all, complete: complete)
            case .incomplete: connection.cancel()
            case .invalid:
                complete()
                self.send(connection, 400)
            case .complete(let request):
                complete()
                self.answer(connection, request)
            }
        }
    }

    private func answer(_ connection: NWConnection, _ request: AgentHTTPRequest) {
        if let code = request.rejection(port: port, token: token) {
            if code == 401 { rejected.withLock { $0 }?() }
            return send(connection, code)
        }
        let rpc = rpc
        Task {
            if let body = await rpc.handle(request.body) { self.send(connection, 200, body) } else { self.send(connection, 202) }
        }
    }

    private func send(_ connection: NWConnection, _ code: Int, _ body: Data = Data()) {
        let reasons = [200: "OK", 202: "Accepted", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found", 405: "Method Not Allowed"]
        let head = "HTTP/1.1 \(code) \(reasons[code] ?? "")\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
    }
}
