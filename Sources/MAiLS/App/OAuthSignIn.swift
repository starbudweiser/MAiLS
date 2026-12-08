import AppKit
import AuthenticationServices
import MAiLSCore

/// Ouvre la page de connexion de Google ou de Microsoft dans la fenêtre sécurisée du système, puis échange le code
/// contre des jetons (maquette `maquettes/oauth.html`). MAiLS ne voit jamais le mot de passe du compte.
@MainActor
final class OAuthSignIn: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = OAuthSignIn()
    private var session: ASWebAuthenticationSession?

    func signIn(_ provider: OAuthProvider, hint: String?) async throws -> OAuthTokens {
        guard provider.isConfigured else { throw OAuthError.notConfigured }
        let bundle = Bundle.main.bundleIdentifier ?? "fr.stephan.mails"
        let pkce = PKCE()
        let state = PKCE.randomString(16)
        let url = OAuth.authorizationURL(provider: provider, bundleID: bundle, state: state, pkce: pkce, loginHint: hint)
        let callback: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: provider.callbackScheme(bundleID: bundle)) { @Sendable url, error in
                // Appelé par le système hors du fil principal : la fermeture ne doit pas être liée au MainActor
                // (sinon Swift 6 arrête l'appli, plantage de la v1.10.0 à la fermeture de la fenêtre).
                if let url { continuation.resume(returning: url) }
                else if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                    continuation.resume(throwing: OAuthError.cancelled)
                } else {
                    continuation.resume(throwing: OAuthError.server(error?.localizedDescription ?? "—"))
                }
            }
            session.presentationContextProvider = self
            self.session = session
            if !session.start() { continuation.resume(throwing: OAuthError.server("ASWebAuthenticationSession")) }
        }
        session = nil
        let code = try OAuth.code(from: callback, expectedState: state)
        return try await OAuth.send(OAuth.exchangeRequest(provider: provider, bundleID: bundle, code: code, pkce: pkce),
                                    provider: provider, previous: nil)
    }

    func cancel() { session?.cancel() }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        if Thread.isMainThread { return MainActor.assumeIsolated { Self.anchor() } }
        return DispatchQueue.main.sync { MainActor.assumeIsolated { Self.anchor() } }
    }

    private static func anchor() -> NSWindow {
        NSApp.keyWindow ?? NSApp.windows.first { $0.isVisible } ?? NSWindow()
    }
}

extension OAuthProvider {
    var displayName: String { self == .google ? "Google" : "Microsoft" }
}

extension AppModel {
    /// Vérifie la réception (IMAP) et l'envoi (SMTP) avec le jeton reçu, sans rien enregistrer. `nil` : tout va bien.
    func verifyOAuth(_ config: AccountConfig, tokens: OAuthTokens) async -> String? {
        let credential = OAuthCredential.bearer(tokens)
        do {
            try await IMAPSession.withSession(endpoint: config.endpoint) { session in
                try await session.login(username: config.username, password: credential)
            }
            if let smtp = config.smtp {
                try await SMTPClient.verify(endpoint: smtp, username: config.username, password: credential)
            }
            return nil
        } catch {
            return L("setup.error.connection", AccountSession.describeForUser(error))
        }
    }

    /// Message lisible pour une connexion par la page du fournisseur qui n'a pas abouti ; `nil` si on l'a simplement fermée.
    static func describeOAuth(_ error: Error, provider: OAuthProvider) -> String? {
        switch error as? OAuthError {
        case .cancelled: nil
        case .notConfigured: L("setup.oauth.notConfigured", provider.displayName)
        case .denied(let text), .server(let text): L("setup.oauth.failed", text)
        case .stateMismatch, .badCallback: L("setup.oauth.failed", "—")
        case .revoked: L("setup.oauth.revoked", provider.displayName)
        case nil: L("setup.oauth.failed", error.localizedDescription)
        }
    }
}
