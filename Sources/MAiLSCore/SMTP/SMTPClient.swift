import Foundation
import NIOCore
import NIOPosix
import NIOSSL

public struct SMTPEndpoint: Sendable, Equatable, Codable {
    public enum Security: String, Sendable, Equatable, Codable {
        /// TLS dès la connexion (port 465).
        case tls
        /// Connexion en clair puis `STARTTLS`, obligatoire (port 587).
        case startTLS
        /// Essais sur la boucle locale seulement.
        case none
    }

    public var host: String
    public var port: UInt16
    public var security: Security

    public init(host: String, port: UInt16, security: Security) {
        self.host = host
        self.port = port
        self.security = security
    }

    var isLoopback: Bool { ["localhost", "127.0.0.1", "::1"].contains(host) }

    /// Serveur d'envoi qui va avec un serveur IMAP connu ; `nil` : saisi à la main.
    public static func matching(imapHost: String) -> SMTPEndpoint? { ProviderPreset.matching(imapHost: imapHost)?.smtp }
}

public enum SMTPError: Error, Equatable {
    case plaintextRefused(host: String)
    case startTLSUnavailable
    case authenticationFailed(String)
    case rejected(String)
    case noRecipient
    /// Rien n'est parti : on peut réessayer sans risque.
    case connection(String)
    /// Le message avait été transmis mais le serveur n'a pas confirmé : il est peut-être parti. Ne jamais renvoyer tout seul.
    case uncertain
}

/// Un envoi SMTP : une connexion, un message.
public enum SMTPClient {
    public static func send(_ message: Data, from sender: String, to recipients: [String], endpoint: SMTPEndpoint,
                            username: String, password storedPassword: String, timeout: TimeAmount = .seconds(60), verifyOnly: Bool = false) async throws {
        guard !recipients.isEmpty || verifyOnly else { throw SMTPError.noRecipient }
        guard verifyOnly || OutgoingMessage.isValid(sender), recipients.allSatisfy(OutgoingMessage.isValid) else {
            throw SMTPError.rejected("adresse non valide")
        }
        guard endpoint.security != .none || endpoint.isLoopback else { throw SMTPError.plaintextRefused(host: endpoint.host) }
        let password: String
        do { password = try await OAuthCredential.loginSecret(storedPassword) } catch {
            throw SMTPError.authenticationFailed(OAuthCredential.revokedDetail)
        }

        let channel: NIOAsyncChannel<ByteBuffer, ByteBuffer>
        do {
            channel = try await ClientBootstrap(group: MultiThreadedEventLoopGroup.singleton)
                .connectTimeout(.seconds(20))
                .connect(host: endpoint.host, port: Int(endpoint.port)) { channel in
                    channel.eventLoop.makeCompletedFuture {
                        if endpoint.security == .tls { try channel.pipeline.syncOperations.addHandler(try tlsHandler(endpoint.host)) }
                        try channel.pipeline.syncOperations.addHandler(IdleStateHandler(readTimeout: timeout))
                        try channel.pipeline.syncOperations.addHandler(CloseWhenIdle())
                        return try NIOAsyncChannel<ByteBuffer, ByteBuffer>(wrappingChannelSynchronously: channel)
                    }
                }
        } catch {
            throw SMTPError.connection(error.localizedDescription)
        }

        var dataSent = false
        do {
            try await channel.executeThenClose { inbound, outbound in
                var replies = Replies(iterator: inbound.makeAsyncIterator())

                func command(_ line: String, expect: Int) async throws -> Reply {
                    try await outbound.write(ByteBuffer(string: line + "\r\n"))
                    let reply = try await replies.next()
                    guard reply.code / 100 == expect else { throw SMTPError.rejected(reply.text) }
                    return reply
                }
                func hello() async throws -> [String] {
                    try await command("EHLO [127.0.0.1]", expect: 2).lines.map { $0.uppercased() }
                }

                let greeting = try await replies.next()
                guard greeting.code == 220 else { throw SMTPError.rejected(greeting.text) }
                var features = try await hello()

                if endpoint.security == .startTLS {
                    guard features.contains(where: { $0.hasPrefix("STARTTLS") }) else { throw SMTPError.startTLSUnavailable }
                    _ = try await command("STARTTLS", expect: 2)
                    // Des octets arrivés avant le chiffrement seraient une injection : on abandonne.
                    guard replies.isEmpty else { throw SMTPError.startTLSUnavailable }
                    let raw = channel.channel
                    try await raw.eventLoop.submit {
                        try raw.pipeline.syncOperations.addHandler(try tlsHandler(endpoint.host), position: .first)
                    }.get()
                    features = try await hello()
                }

                // Un serveur d'essai local peut ne pas demander d'authentification ; ailleurs elle est obligatoire.
                if let auth = features.first(where: { $0.hasPrefix("AUTH") }) {
                    do {
                        if password.hasPrefix(OAuthCredential.bearerPrefix) {
                            let token = OAuth.xoauth2(user: username, accessToken: String(password.dropFirst(OAuthCredential.bearerPrefix.count)))
                            _ = try await command("AUTH XOAUTH2 \(token)", expect: 2)
                        } else if auth.contains("PLAIN") {
                            let token = Data("\0\(username)\0\(password)".utf8).base64EncodedString()
                            _ = try await command("AUTH PLAIN \(token)", expect: 2)
                        } else {
                            _ = try await command("AUTH LOGIN", expect: 3)
                            _ = try await command(Data(username.utf8).base64EncodedString(), expect: 3)
                            _ = try await command(Data(password.utf8).base64EncodedString(), expect: 2)
                        }
                    } catch SMTPError.rejected(let text) {
                        throw SMTPError.authenticationFailed(text)
                    }
                } else if !endpoint.isLoopback {
                    throw SMTPError.authenticationFailed("le serveur ne propose pas d'authentification")
                }

                if verifyOnly {
                    try? await outbound.write(ByteBuffer(string: "QUIT\r\n"))
                    return
                }
                _ = try await command("MAIL FROM:<\(sender)>", expect: 2)
                // Un destinataire refusé annule tout : rien ne part à moitié.
                for recipient in recipients { _ = try await command("RCPT TO:<\(recipient)>", expect: 2) }
                _ = try await command("DATA", expect: 3)
                dataSent = true
                try await outbound.write(ByteBuffer(bytes: dotStuffed(message)))
                let accepted = try await replies.next()
                guard accepted.code / 100 == 2 else {
                    dataSent = false  // refus explicite : il n'est pas parti
                    throw SMTPError.rejected(accepted.text)
                }
                dataSent = false
                try? await outbound.write(ByteBuffer(string: "QUIT\r\n"))
            }
        } catch {
            if dataSent { throw SMTPError.uncertain }
            if let known = error as? SMTPError { throw known }
            throw SMTPError.connection(error.localizedDescription)
        }
    }

    /// Connexion et authentification seulement (ajout d'un compte) : rien n'est envoyé.
    public static func verify(endpoint: SMTPEndpoint, username: String, password: String) async throws {
        try await send(Data(), from: "", to: [], endpoint: endpoint, username: username, password: password, timeout: .seconds(30), verifyOnly: true)
    }

    /// Double les points en début de ligne et termine par la ligne « . » (RFC 5321 § 4.5.2).
    static func dotStuffed(_ message: Data) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(message.count + 16)
        var lineStart = true
        for byte in message {
            if lineStart && byte == 46 { out.append(46) }
            out.append(byte)
            lineStart = byte == 10
        }
        if !lineStart { out += [13, 10] }
        out += [46, 13, 10]
        return out
    }

    private static func tlsHandler(_ host: String) throws -> NIOSSLClientHandler {
        var configuration = TLSConfiguration.makeClientConfiguration()
        configuration.minimumTLSVersion = .tlsv12
        return try NIOSSLClientHandler(context: try NIOSSLContext(configuration: configuration), serverHostname: host)
    }

    struct Reply: Sendable {
        var code: Int
        var lines: [String]
        var text: String { "\(code) \(lines.joined(separator: " "))" }
    }

    /// Lit les réponses ligne à ligne ; une réponse peut en compter plusieurs (`250-…` puis `250 …`).
    struct Replies {
        var iterator: NIOAsyncChannelInboundStream<ByteBuffer>.AsyncIterator
        var buffer: [UInt8] = []
        var isEmpty: Bool { buffer.isEmpty }

        mutating func next() async throws -> Reply {
            var lines: [String] = []
            while true {
                while let end = buffer.firstIndex(of: 10) {
                    let line = String(decoding: buffer[..<end], as: UTF8.self).trimmingCharacters(in: .newlines)
                    buffer.removeSubrange(...end)
                    guard line.count >= 3, let code = Int(line.prefix(3)) else { throw SMTPError.connection("unreadable reply") }
                    lines.append(String(line.dropFirst(4)))
                    if line.dropFirst(3).first != "-" { return Reply(code: code, lines: lines) }
                    guard lines.count < 200 else { throw SMTPError.connection("reply too long") }
                }
                guard let chunk = try await iterator.next() else { throw SMTPError.connection("connection closed") }
                buffer += chunk.readableBytesView
                guard buffer.count < 65_536 else { throw SMTPError.connection("reply too long") }
            }
        }
    }

    /// Un serveur muet ne bloque pas l'envoi indéfiniment.
    private final class CloseWhenIdle: ChannelInboundHandler {
        typealias InboundIn = ByteBuffer

        func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
            if event is IdleStateHandler.IdleStateEvent { context.close(promise: nil) }
            context.fireUserInboundEventTriggered(event)
        }
    }
}
