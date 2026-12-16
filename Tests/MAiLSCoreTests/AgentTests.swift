import Foundation
import Testing
@testable import MAiLSCore

private struct EchoMailbox: AgentMailbox {
    func tools() async -> [AgentTool] { [AgentTool(name: "ping_tool", description: "d", schema: #"{"type":"object"}"#)] }
    func call(_ name: String, arguments: [String: AgentValue]) async -> AgentReply { AgentReply(name) }
}

@Suite struct AgentTests {
    private func request(_ headers: String, method: String = "POST", body: String = "{}") -> AgentHTTPRequest? {
        let raw = "\(method) /mcp HTTP/1.1\r\n\(headers)Content-Length: \(body.utf8.count)\r\n\r\n\(body)"
        if case .complete(let r) = AgentHTTPRequest.parse(Data(raw.utf8)) { return r }
        return nil
    }

    @Test func onlyTheLocalHolderOfTheKeyGetsIn() throws {
        let good = "Host: 127.0.0.1:47600\r\nAuthorization: Bearer secret\r\n"
        #expect(try #require(request(good)).rejection(port: 47600, token: "secret") == nil)
        #expect(try #require(request(good)).rejection(port: 47600, token: "other") == 401)
        #expect(try #require(request(good)).rejection(port: 47600, token: "") == 401)
        #expect(try #require(request("Host: evil.example\r\nAuthorization: Bearer secret\r\n")).rejection(port: 47600, token: "secret") == 403)
        #expect(try #require(request(good + "Origin: https://evil.example\r\n")).rejection(port: 47600, token: "secret") == 403)
        #expect(try #require(request(good, method: "GET")).rejection(port: 47600, token: "secret") == 405)
    }

    @Test func malformedRequestsAreRefused() {
        let tooBig = "POST /mcp HTTP/1.1\r\nContent-Length: 99999999\r\n\r\n"
        guard case .invalid = AgentHTTPRequest.parse(Data(tooBig.utf8)) else { Issue.record("taille non bornée"); return }
        let twice = "POST /mcp HTTP/1.1\r\nHost: a\r\nHost: b\r\n\r\n"
        guard case .invalid = AgentHTTPRequest.parse(Data(twice.utf8)) else { Issue.record("hôte en double"); return }
        guard case .incomplete = AgentHTTPRequest.parse(Data("POST /mcp".utf8)) else { Issue.record("attendu incomplet"); return }
    }

    @Test func protocolAnswers() async throws {
        let rpc = AgentRPC(mailbox: EchoMailbox())
        func ask(_ text: String) async -> String { String(decoding: await rpc.handle(Data(text.utf8)) ?? Data(), as: UTF8.self) }
        #expect(await ask(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26"}}"#).contains("2025-03-26"))
        #expect(await ask(#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#).contains("ping_tool"))
        #expect(await ask(#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"x"}}"#).contains(#""text":"x""#))
        #expect(await rpc.handle(Data(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#.utf8)) == nil)
    }

    @Test func theServerAnswersOverTheLoopback() async throws {
        let port = UInt16.random(in: 48_000...48_900)
        let server = AgentServer(port: port, token: "secret", mailbox: EchoMailbox())
        try server.start { _ in }
        defer { server.stop() }
        try await Task.sleep(for: .milliseconds(300))
        func post(_ key: String) async throws -> (Int, String) {
            var request = URLRequest(url: try #require(URL(string: "http://127.0.0.1:\(port)/mcp")))
            request.httpMethod = "POST"
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            request.httpBody = Data(#"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#.utf8)
            let (data, response) = try await URLSession.shared.data(for: request)
            return ((response as? HTTPURLResponse)?.statusCode ?? 0, String(decoding: data, as: UTF8.self))
        }
        let good = try await post("secret")
        #expect(good.0 == 200 && good.1.contains("ping_tool"))
        #expect(try await post("wrong").0 == 401)
    }

    @Test func rightsAreAppliedOnEveryCall() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("agent-\(UUID().uuidString).db").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        let store = try MailStore(path: path)
        let account = try await store.ensureAccount(label: "a", host: "h", port: 993, username: "u")
        _ = try await store.ensureFolder(accountID: account, path: "INBOX", role: "inbox")
        _ = try await store.ensureFolder(accountID: account, path: "Private", role: nil)
        func mail(_ rights: AgentPermissions) -> AgentMail {
            AgentMail(store: store, accountID: account, host: .init(
                permissions: { rights }, bytes: { _, _ in [] }, perform: { _, _, _ in Issue.record("aucune action attendue"); return 0 },
                confirm: { _ in false }, log: { _ in }))
        }
        var rights = AgentPermissions()
        #expect(await mail(rights).tools().isEmpty)
        #expect(await mail(rights).call("list_folders", arguments: [:]).isError)
        rights.enabled = true
        #expect(await mail(rights).tools().map(\.name).contains("move_messages") == false)
        let folders = await mail(rights).call("list_folders", arguments: [:])
        #expect(folders.text.contains("INBOX") && !folders.text.contains("Private"))
        #expect(await mail(rights).call("list_messages", arguments: ["folder": .string("Private")]).isError)
        #expect(await mail(rights).call("archive_messages", arguments: ["folder": .string("INBOX"), "uids": .numbers([1])]).isError)
        rights.organize = true
        _ = try await store.ensureFolder(accountID: account, path: "Archive", role: "archive")
        // L'utilisateur refuse : rien ne part.
        #expect(await mail(rights).call("archive_messages", arguments: ["folder": .string("INBOX"), "uids": .numbers([1])]).isError)
        #expect(await mail(rights).tools().contains { $0.name.contains("delete") || $0.name.contains("send") } == false)
        #expect(await mail(rights).tools().contains { $0.name == "trash_messages" })
    }

    @Test func theRawSourceIsReadOnlyInVisibleFolders() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("agent-\(UUID().uuidString).db").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        let store = try MailStore(path: path)
        let account = try await store.ensureAccount(label: "a", host: "h", port: 993, username: "u")
        _ = try await store.ensureFolder(accountID: account, path: "INBOX", role: "inbox")
        _ = try await store.ensureFolder(accountID: account, path: "Private", role: nil)
        let raw = Array("From: alerte@linkedin.com\r\nSubject: Offres\r\n\r\n<a href=\"https://x\">Poste</a>".utf8)
        let rights: AgentPermissions = { var r = AgentPermissions(); r.enabled = true; return r }()
        let mail = AgentMail(store: store, accountID: account, host: .init(
            permissions: { rights }, bytes: { _, _ in raw }, perform: { _, _, _ in 0 }, confirm: { _ in false }, log: { _ in }))
        #expect(await mail.tools().map(\.name).contains("read_message_source"))
        let reply = await mail.call("read_message_source", arguments: ["folder": .string("INBOX"), "uid": .number(7)])
        #expect(!reply.isError && reply.text.contains(Data(raw).base64EncodedString()))
        #expect(await mail.call("read_message_source", arguments: ["folder": .string("Private"), "uid": .number(7)]).isError)
    }

    @Test func theSelectedMessageIsReadableEvenFromAHiddenFolder() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("agent-\(UUID().uuidString).db").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        let store = try MailStore(path: path)
        let account = try await store.ensureAccount(label: "a", host: "h", port: 993, username: "u")
        _ = try await store.ensureFolder(accountID: account, path: "INBOX", role: "inbox")
        _ = try await store.ensureFolder(accountID: account, path: "Private", role: nil)
        let hidden = try #require(try await store.folderSummaries(accountID: account).first { $0.path == "Private" })
        let picked = MessageSummary(uid: 7, subject: "x", sentAt: 0, flags: [], folderID: hidden.id)
        let rights: AgentPermissions = { var r = AgentPermissions(); r.enabled = true; return r }()
        let raw = Array("Subject: x\r\n\r\nbonjour".utf8)
        let mail = AgentMail(store: store, accountID: account, host: .init(
            permissions: { rights }, bytes: { _, _ in raw }, perform: { _, _, _ in 0 }, confirm: { _ in false }, log: { _ in },
            selection: { picked }))
        #expect(await mail.call("selected_message", arguments: [:]).text.contains("\"selected\":true"))
        let read = await mail.call("read_message_source", arguments: ["folder": .string("Private"), "uid": .number(7)])
        #expect(!read.isError && read.text.contains(Data(raw).base64EncodedString()))
        #expect(await mail.call("read_message_source", arguments: ["folder": .string("Private"), "uid": .number(8)]).isError)
        #expect(await mail.call("list_messages", arguments: ["folder": .string("Private")]).isError)
    }
}
