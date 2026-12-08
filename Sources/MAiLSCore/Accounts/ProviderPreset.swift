import Foundation

/// Les services dont MAiLS connaît les serveurs. Connexions chiffrées seulement.
public struct ProviderPreset: Sendable, Equatable, Identifiable {
    public enum Secret: Sendable, Equatable {
        /// Mot de passe d'application créé chez le fournisseur.
        case appPassword
        case password
        /// Connexion par la page du fournisseur : pas encore prise en charge.
        case oauthLater
        /// Connexion par la page du fournisseur seulement (Microsoft refuse les mots de passe).
        case oauth
        /// Serveurs à saisir.
        case manual
    }

    public let id: String
    public let name: String
    public let imapHost: String
    public let smtp: SMTPEndpoint?
    public let secret: Secret
    /// Free s'identifie avec la partie de l'adresse avant l'arobase.
    public var userIsLocalPart = false
    public let helpURL: String?
    /// Connexion par la page du fournisseur (Gmail la propose à côté du mot de passe d'application).
    public var oauth: OAuthProvider?

    public static let all: [ProviderPreset] = [
        .init(id: "icloud", name: "iCloud", imapHost: "imap.mail.me.com", smtp: .init(host: "smtp.mail.me.com", port: 587, security: .startTLS),
              secret: .appPassword, helpURL: "https://support.apple.com/102654"),
        .init(id: "gmail", name: "Gmail", imapHost: "imap.gmail.com", smtp: .init(host: "smtp.gmail.com", port: 465, security: .tls),
              secret: .appPassword, helpURL: "https://support.google.com/accounts/answer/185833", oauth: .google),
        .init(id: "outlook", name: "Outlook / Hotmail", imapHost: "outlook.office365.com",
              smtp: .init(host: "smtp.office365.com", port: 587, security: .startTLS), secret: .oauth, helpURL: nil, oauth: .microsoft),
        .init(id: "yahoo", name: "Yahoo", imapHost: "imap.mail.yahoo.com", smtp: .init(host: "smtp.mail.yahoo.com", port: 465, security: .tls),
              secret: .appPassword, helpURL: "https://help.yahoo.com/kb/SLN15241.html"),
        .init(id: "orange", name: "Orange", imapHost: "imap.orange.fr", smtp: .init(host: "smtp.orange.fr", port: 465, security: .tls),
              secret: .password, helpURL: nil),
        .init(id: "free", name: "Free", imapHost: "imap.free.fr", smtp: .init(host: "smtp.free.fr", port: 465, security: .tls),
              secret: .password, userIsLocalPart: true, helpURL: nil),
        .init(id: "fastmail", name: "Fastmail", imapHost: "imap.fastmail.com", smtp: .init(host: "smtp.fastmail.com", port: 465, security: .tls),
              secret: .appPassword, helpURL: "https://www.fastmail.help/hc/en-us/articles/360058752854"),
        .init(id: "infomaniak", name: "Infomaniak", imapHost: "mail.infomaniak.com", smtp: .init(host: "mail.infomaniak.com", port: 465, security: .tls),
              secret: .password, helpURL: nil),
        .init(id: "manual", name: "IMAP", imapHost: "", smtp: nil, secret: .manual, helpURL: nil),
    ]

    public static func matching(imapHost: String) -> ProviderPreset? {
        all.first { !$0.imapHost.isEmpty && $0.imapHost == imapHost.lowercased() }
    }

    /// Le compte correspondant à une adresse saisie.
    public func account(address: String, label: String) -> AccountConfig {
        let email = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = userIsLocalPart ? String(email.prefix { $0 != "@" }) : email
        var config = AccountConfig(label: label.isEmpty ? name : label, host: imapHost, port: 993, useTLS: true, username: user)
        config.email = email
        config.smtp = smtp
        return config
    }
}
