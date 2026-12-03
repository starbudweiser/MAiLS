import Foundation
import Testing
@testable import MAiLSCore

/// Lance `Fixtures/fake_smtp_server.py` pour la durée d'un test.
private final class SMTPServer {
    let port = UInt16.random(in: 40000...49000)
    let out = NSTemporaryDirectory() + "smtp-\(UUID().uuidString)"
    private let process = Process()

    init(drop: Bool = false) throws {
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["python3", "-I", root.appendingPathComponent("Fixtures/fake_smtp_server.py").path,
                             "--port", "\(port)", "--out", out] + (drop ? ["--drop"] : [])
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        guard String(decoding: pipe.fileHandleForReading.availableData, as: UTF8.self).contains("prêt") else {
            throw NSError(domain: "SMTPServer", code: 1)
        }
    }

    deinit { process.terminate() }

    var endpoint: SMTPEndpoint { SMTPEndpoint(host: "127.0.0.1", port: port, security: .none) }
    func received(_ name: String) -> Data? { FileManager.default.contents(atPath: "\(out)/\(name)") }
}

@Suite struct SMTPTests {
    private let body = Data("Subject: x\r\n\r\n.point en debut\r\n..deux\r\nfin".utf8)

    private func send(_ server: SMTPServer, to: [String] = ["zoe@exemple.fr", "cache@exemple.fr"], password: String = "test") async throws {
        try await SMTPClient.send(body, from: "moi@exemple.fr", to: to, endpoint: server.endpoint, username: "test", password: password)
    }

    @Test func envoiCompletAvecPointsDoubles() async throws {
        let server = try SMTPServer()
        try await send(server)
        #expect(server.received("message-1.eml") == body + Data("\r\n".utf8))
        #expect(server.received("message-1.env") == Data("moi@exemple.fr\nzoe@exemple.fr\ncache@exemple.fr".utf8))
    }

    @Test func refusNEnvoieRien() async throws {
        let server = try SMTPServer()
        await #expect(throws: SMTPError.rejected("550 destinataire inconnu")) {
            try await send(server, to: ["zoe@exemple.fr", "inconnu@exemple.fr"])
        }
        await #expect(throws: SMTPError.authenticationFailed("535 mot de passe refuse")) { try await send(server, password: "faux") }
        #expect(server.received("message-1.eml") == nil)
    }

    @Test func coupureApresLeMessageSignaleeCommeIncertaine() async throws {
        let server = try SMTPServer(drop: true)
        await #expect(throws: SMTPError.uncertain) { try await send(server) }
    }

    @Test func jamaisEnClairHorsDeLaMachine() async {
        let endpoint = SMTPEndpoint(host: "smtp.exemple.fr", port: 25, security: .none)
        await #expect(throws: SMTPError.plaintextRefused(host: "smtp.exemple.fr")) {
            try await SMTPClient.send(Data(), from: "a@b.fr", to: ["c@d.fr"], endpoint: endpoint, username: "a", password: "b")
        }
    }
}
