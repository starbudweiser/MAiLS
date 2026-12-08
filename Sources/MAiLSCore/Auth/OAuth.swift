import CryptoKit
import Foundation

/// Connexion par la page de Google ou de Microsoft (OAuth 2.0, client public avec PKCE, sans secret).
/// Maquette `maquettes/oauth.html`. Les jetons restent au Trousseau, à la place du mot de passe.
public enum OAuthProvider: String, Codable, Sendable, CaseIterable {
    case google, microsoft

    /// Identifiants des applis inscrites chez Google et Microsoft (voir `docs/OAUTH.md`). Pas secrets : client public.
    public var clientID: String {
        switch self {
        case .google: OAuthClients.google
        case .microsoft: OAuthClients.microsoft
        }
    }

    public var isConfigured: Bool { !clientID.isEmpty }

    var authorizeURL: URL {
        switch self {
        case .google: URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        case .microsoft: URL(string: "https://login.microsoftonline.com/common/oauth2/v2.0/authorize")!
        }
    }

    var tokenURL: URL {
        switch self {
        case .google: URL(string: "https://oauth2.googleapis.com/token")!
        case .microsoft: URL(string: "https://login.microsoftonline.com/common/oauth2/v2.0/token")!
        }
    }

    /// Lire et envoyer le courrier, plus l'adresse du compte ; `offline_access` donne le jeton de renouvellement chez Microsoft.
    var scopes: String {
        switch self {
        case .google: "https://mail.google.com/ openid email"
        case .microsoft: "https://outlook.office.com/IMAP.AccessAsUser.All https://outlook.office.com/SMTP.Send offline_access openid email"
        }
    }

    /// Schéma de retour vers l'appli. Google : identifiant à l'envers (client de type iOS) ; Microsoft : `msauth.<bundle>`.
    public func callbackScheme(bundleID: String) -> String {
        switch self {
        case .google: "com.googleusercontent.apps." + clientID.replacingOccurrences(of: ".apps.googleusercontent.com", with: "")
        case .microsoft: "msauth." + bundleID
        }
    }

    public func redirectURI(bundleID: String) -> String {
        switch self {
        case .google: callbackScheme(bundleID: bundleID) + ":/oauth2redirect"
        case .microsoft: callbackScheme(bundleID: bundleID) + "://auth"
        }
    }
}

/// Code vérificateur et son empreinte (RFC 7636, S256).
public struct PKCE: Sendable, Equatable {
    public let verifier: String
    public let challenge: String

    public init(verifier: String = PKCE.randomString(48)) {
        self.verifier = verifier
        challenge = PKCE.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    public static func randomString(_ bytes: Int) -> String {
        var data = Data(count: bytes)
        for i in data.indices { data[i] = UInt8.random(in: 0...255) }
        return base64URL(data)
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// Jetons d'un compte, gardés au Trousseau sous la clé du compte.
public struct OAuthTokens: Codable, Sendable, Equatable {
    public var provider: OAuthProvider
    public var accessToken: String
    public var refreshToken: String
    public var expiresAt: Date
    public var email: String?

    /// Renouvelé cinq minutes avant l'échéance.
    public func isFresh(now: Date = Date()) -> Bool { expiresAt.timeIntervalSince(now) > 300 }
}

public enum OAuthError: Error, Equatable {
    case notConfigured
    case cancelled
    case badCallback
    case stateMismatch
    case denied(String)
    /// Le fournisseur a retiré l'autorisation (mot de passe changé, accès révoqué) : il faut se reconnecter.
    case revoked
    case server(String)
}

public enum OAuth {
    // MARK: Autorisation

    public static func authorizationURL(provider: OAuthProvider, bundleID: String, state: String, pkce: PKCE, loginHint: String?) -> URL {
        var parts = URLComponents(url: provider.authorizeURL, resolvingAgainstBaseURL: false)!
        var items = [
            URLQueryItem(name: "client_id", value: provider.clientID),
            URLQueryItem(name: "redirect_uri", value: provider.redirectURI(bundleID: bundleID)),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: provider.scopes),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
        ]
        switch provider {
        case .google:
            // Sans « consent », Google ne redonne pas de jeton de renouvellement à un compte déjà autorisé.
            items += [URLQueryItem(name: "access_type", value: "offline"), URLQueryItem(name: "prompt", value: "consent")]
        case .microsoft:
            items.append(URLQueryItem(name: "prompt", value: "select_account"))
        }
        if let hint = loginHint?.trimmingCharacters(in: .whitespaces), hint.contains("@") {
            items.append(URLQueryItem(name: "login_hint", value: hint))
        }
        parts.queryItems = items
        return parts.url!
    }

    /// Le code renvoyé par la page du fournisseur ; l'état doit être celui qu'on a envoyé.
    public static func code(from callback: URL, expectedState: String) throws -> String {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        if let error = value("error") { throw OAuthError.denied(value("error_description") ?? error) }
        guard value("state") == expectedState else { throw OAuthError.stateMismatch }
        guard let code = value("code"), !code.isEmpty else { throw OAuthError.badCallback }
        return code
    }

    // MARK: Jetons

    public static func exchangeRequest(provider: OAuthProvider, bundleID: String, code: String, pkce: PKCE) -> URLRequest {
        form(provider.tokenURL, [
            "client_id": provider.clientID,
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": provider.redirectURI(bundleID: bundleID),
            "code_verifier": pkce.verifier,
        ] + (provider == .microsoft ? ["scope": provider.scopes] : [:]))
    }

    public static func refreshRequest(_ tokens: OAuthTokens) -> URLRequest {
        form(tokens.provider.tokenURL, [
            "client_id": tokens.provider.clientID,
            "grant_type": "refresh_token",
            "refresh_token": tokens.refreshToken,
        ] + (tokens.provider == .microsoft ? ["scope": tokens.provider.scopes] : [:]))
    }

    /// Réponse du point « token ». Google ne renvoie pas toujours de nouveau jeton de renouvellement : on garde l'ancien.
    public static func tokens(from data: Data, status: Int, provider: OAuthProvider, previous: OAuthTokens?, now: Date = Date()) throws -> OAuthTokens {
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard status == 200 else {
            let error = json["error"] as? String ?? "HTTP \(status)"
            if error == "invalid_grant" { throw OAuthError.revoked }
            throw OAuthError.server((json["error_description"] as? String) ?? error)
        }
        guard let access = json["access_token"] as? String,
              let refresh = (json["refresh_token"] as? String) ?? previous?.refreshToken else { throw OAuthError.server("jeton absent") }
        let lifetime = (json["expires_in"] as? Double) ?? Double(json["expires_in"] as? String ?? "") ?? 3600
        let email = (json["id_token"] as? String).flatMap(emailInIDToken) ?? previous?.email
        return OAuthTokens(provider: provider, accessToken: access, refreshToken: refresh,
                           expiresAt: now.addingTimeInterval(lifetime), email: email)
    }

    /// Adresse du compte, lue dans le jeton d'identité (non vérifié : il vient directement du fournisseur, en HTTPS).
    static func emailInIDToken(_ token: String) -> String? {
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var payload = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while payload.count % 4 != 0 { payload += "=" }
        guard let data = Data(base64Encoded: payload),
              let claims = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let email = (claims["email"] as? String) ?? (claims["preferred_username"] as? String)
        return email?.contains("@") == true ? email?.lowercased() : nil
    }

    private static func form(_ url: URL, _ fields: [String: String]) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        request.httpBody = Data(fields.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&").utf8)
        request.timeoutInterval = 30
        return request
    }

    public static func send(_ request: URLRequest, provider: OAuthProvider, previous: OAuthTokens?) async throws -> OAuthTokens {
        let (data, response) = try await URLSession.shared.data(for: request)
        return try tokens(from: data, status: (response as? HTTPURLResponse)?.statusCode ?? 0, provider: provider, previous: previous)
    }

    // MARK: SASL XOAUTH2

    /// `user=…^Aauth=Bearer …^A^A`, en base 64 (IMAP `AUTHENTICATE XOAUTH2` et SMTP `AUTH XOAUTH2`).
    public static func xoauth2(user: String, accessToken: String) -> String {
        Data(xoauth2Raw(user: user, accessToken: accessToken).utf8).base64EncodedString()
    }

    /// La même chaîne avant base 64 (la bibliothèque IMAP encode elle-même la réponse initiale).
    public static func xoauth2Raw(user: String, accessToken: String) -> String {
        "user=\(user)\u{1}auth=Bearer \(accessToken)\u{1}\u{1}"
    }
}

private func + (lhs: [String: String], rhs: [String: String]) -> [String: String] { lhs.merging(rhs) { $1 } }

/// Ce que le Trousseau garde pour un compte : un mot de passe, ou des jetons OAuth préfixés.
/// `resolve` donne ce qu'il faut passer à la connexion : le mot de passe, ou `xoauth2:` suivi d'un jeton d'accès valide.
public enum OAuthCredential {
    static let storedPrefix = "oauth2:"
    public static let bearerPrefix = "xoauth2:"

    public static func encode(_ tokens: OAuthTokens) -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return storedPrefix + String(decoding: (try? encoder.encode(tokens)) ?? Data(), as: UTF8.self)
    }

    public static func decode(_ stored: String) -> OAuthTokens? {
        guard stored.hasPrefix(storedPrefix) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(OAuthTokens.self, from: Data(stored.dropFirst(storedPrefix.count).utf8))
    }

    public static func isOAuth(_ stored: String) -> Bool { stored.hasPrefix(storedPrefix) }

    /// Détail d'`authenticationFailed` quand le fournisseur a retiré l'autorisation.
    public static let revokedDetail = "oauth-revoked"

    /// Les connexions ponctuelles (envoi, brouillons, apprentissage, pastille) reçoivent ce qui est au Trousseau :
    /// des jetons y sont renouvelés au besoin, sans réenregistrement.
    static func loginSecret(_ password: String) async throws -> String {
        guard isOAuth(password) else { return password }
        do { return try await resolve(password, key: nil, store: nil) } catch OAuthError.revoked {
            throw MoteurError.authenticationFailed(revokedDetail)
        }
    }

    /// Jeton d'accès sous la forme reconnue par `IMAPSession.login` et `SMTPClient`.
    public static func bearer(_ tokens: OAuthTokens) -> String { bearerPrefix + tokens.accessToken }

    /// Un mot de passe passe tel quel. Des jetons périmés sont renouvelés (un seul renouvellement à la fois par compte)
    /// et réenregistrés au Trousseau sous `key`.
    public static func resolve(_ stored: String, key: String?, store: SecretStore?) async throws -> String {
        guard let tokens = decode(stored) else { return stored }
        if tokens.isFresh() { return bearer(tokens) }
        let fresh = try await RefreshGate.shared.refresh(tokens, key: key, store: store)
        return bearer(fresh)
    }
}

/// Microsoft remplace le jeton de renouvellement à chaque usage : deux renouvellements simultanés en perdraient un.
actor RefreshGate {
    static let shared = RefreshGate()
    private var running: [String: Task<OAuthTokens, Error>] = [:]

    func refresh(_ tokens: OAuthTokens, key: String?, store: SecretStore?) async throws -> OAuthTokens {
        let id = key ?? tokens.refreshToken
        if let task = running[id] { return try await task.value }
        let task = Task<OAuthTokens, Error> {
            // Un autre chemin a peut-être déjà renouvelé : le Trousseau fait foi.
            if let key, let store, let current = (try? store.password(for: key)).flatMap(OAuthCredential.decode), current.isFresh() {
                return current
            }
            let latest = key.flatMap { k in (try? store?.password(for: k)).flatMap { $0.flatMap(OAuthCredential.decode) } } ?? tokens
            let fresh = try await OAuth.send(OAuth.refreshRequest(latest), provider: latest.provider, previous: latest)
            if let key, let store { try? store.setPassword(OAuthCredential.encode(fresh), for: key) }
            return fresh
        }
        running[id] = task
        defer { running[id] = nil }
        return try await task.value
    }
}
