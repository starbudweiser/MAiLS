import CryptoKit
import Foundation

extension AccountConfig {
    /// L'adresse d'expéditeur : l'identifiant s'il en est une, sinon celle d'iCloud.
    public var emailAddress: String {
        if let email, !email.isEmpty { return email }
        if username.contains("@") { return username }
        return host.lowercased() == "imap.mail.me.com" ? "\(username)@icloud.com" : "\(username)@\(host)"
    }
}

extension Draft {
    /// Met le brouillon en forme : texte, version HTML et images de la signature placée avant le texte repris.
    /// `writtenHTML` : le texte écrit, déjà mis en forme (sans le message cité) ; sans lui, le texte brut est repris tel quel.
    public func message(from: MailAddress, signature: RenderedSignature?, writtenHTML: String? = nil) -> OutgoingMessage {
        var written = body
        var quoted = ""
        if let quoteHeader, let range = body.range(of: quoteHeader, options: .backwards) {
            written = String(body[..<range.lowerBound])
            quoted = String(body[range.lowerBound...])
        }
        written = written.replacingOccurrences(of: RichImage.placeholder, with: "[image]")
        while written.last?.isWhitespace == true { written.removeLast() }
        var text = written
        var html: String?
        // Une image placée dans le texte part avec lui ; si le texte ne l'appelle plus (supprimée), elle ne part pas du tout.
        var files = attachments.filter { file in file.contentID.map { writtenHTML?.contains("cid:\($0)") == true } ?? true }
        let style = "font-family:-apple-system,Helvetica,Arial,sans-serif;font-size:14px;white-space:pre-wrap"
        let writtenPart = writtenHTML ?? "<div style=\"\(style)\">\(Self.escaped(written))</div>"
        if let signature {
            text += signature.text.hasPrefix("--") ? "\n\n\(signature.text)" : "\n\n-- \n\(signature.text)"
            var page = "<!doctype html><html><body>\(writtenPart)<br>\(signature.html)"
            if !quoted.isEmpty { page += "<br><div style=\"\(style)\">\(Self.escaped(quoted))</div>" }
            html = page + "</body></html>"
            files += signature.attachments.enumerated().map { index, image in
                let ext = image.mimeType == "image/gif" ? "gif" : "png"
                return OutgoingAttachment(filename: "signature-\(index + 1).\(ext)", mimeType: image.mimeType, data: image.png, contentID: image.contentID)
            }
        }
        // Message cité à part : il part en citation HTML avec sa mise en page, après la signature.
        let cited = quote.flatMap { $0.included ? $0 : nil }
        if let cited {
            var page = html.map { String($0.dropLast("</body></html>".count)) } ?? "<!doctype html><html><body>\(writtenPart)"
            page += "<br>\(cited.blockquote)"
            html = page + "</body></html>"
            text += "\n\n\(cited.plainQuoted)"
        }
        // Texte mis en forme sans signature : la version HTML part quand même.
        if html == nil, writtenHTML != nil {
            var page = "<!doctype html><html><body>\(writtenPart)"
            if !quoted.isEmpty { page += "<br><div style=\"\(style)\">\(Self.escaped(quoted))</div>" }
            html = page + "</body></html>"
        }
        if !quoted.isEmpty { text += "\n\n\(quoted)" }
        return OutgoingMessage(from: from, to: Self.addresses(to).valid, cc: Self.addresses(cc).valid, bcc: Self.addresses(bcc ?? "").valid, subject: subject,
                               text: text, html: html, attachments: files, inReplyTo: inReplyTo, references: references)
    }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }
}

/// Envoie un message puis en dépose la copie dans « Envoyés ».
public enum MailSender {
    public enum Outcome: Sendable, Equatable {
        case sent
        /// Parti, mais la copie n'a pas pu être déposée : ne surtout pas renvoyer.
        case sentWithoutCopy
    }

    public static func send(_ message: OutgoingMessage, account: AccountConfig, password: String, smtp: SMTPEndpoint,
                            sentPath: String?) async throws -> Outcome {
        let data = message.data()
        try await SMTPClient.send(data, from: message.from.email, to: message.recipients, endpoint: smtp,
                                  username: smtp.host == "smtp.mail.me.com" ? account.emailAddress : account.username, password: password)
        // Gmail range lui-même ce qu'il envoie.
        guard smtp.host != "smtp.gmail.com" else { return .sent }
        guard let sentPath else { return .sentWithoutCopy }
        do {
            try await IMAPSession.withSession(endpoint: account.endpoint) { session in
                try await session.login(username: account.username, password: password)
                try await session.append(data, to: sentPath)
            }
            return .sent
        } catch {
            return .sentWithoutCopy
        }
    }
}

/// Brouillons gardés sur ce Mac, un fichier par contexte (nouveau message, réponse à tel message…).
public struct DraftStore: Sendable {
    let folder: URL

    public init(folder: URL) { self.folder = folder }

    private func file(_ key: String) -> URL {
        let name = SHA256.hash(data: Data(key.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent("\(name).json")
    }

    public func load(_ key: String) -> Draft? {
        (try? Data(contentsOf: file(key))).flatMap { try? JSONDecoder().decode(Draft.self, from: $0) }
    }

    public func save(_ draft: Draft, for key: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(draft).write(to: file(key), options: .atomic)
    }

    public func delete(_ key: String) { try? FileManager.default.removeItem(at: file(key)) }

    public func deleteAll() { try? FileManager.default.removeItem(at: folder) }
}
