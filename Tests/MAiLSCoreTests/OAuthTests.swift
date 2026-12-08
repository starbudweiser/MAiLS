import Foundation
import Testing
@testable import MAiLSCore

@Suite("Connexion Google et Microsoft")
struct OAuthTests {
    @Test func pkceSuitLExempleDeLaRFC() {
        let pkce = PKCE(verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
        #expect(pkce.challenge == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    @Test func urlDAutorisation() throws {
        let url = OAuth.authorizationURL(provider: .microsoft, bundleID: "fr.stephan.mails", state: "abc",
                                         pkce: PKCE(verifier: "v"), loginHint: "moi@outlook.fr")
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        #expect(url.host == "login.microsoftonline.com")
        #expect(value("redirect_uri") == "msauth.fr.stephan.mails://auth")
        #expect(value("code_challenge_method") == "S256")
        #expect(value("state") == "abc")
        #expect(value("login_hint") == "moi@outlook.fr")
        #expect(value("scope")?.contains("offline_access") == true)
    }

    @Test func codeDeRetourEtEtatVerifie() throws {
        let ok = try #require(URL(string: "msauth.fr.stephan.mails://auth?code=XYZ&state=abc"))
        #expect(try OAuth.code(from: ok, expectedState: "abc") == "XYZ")
        #expect(throws: OAuthError.stateMismatch) { try OAuth.code(from: ok, expectedState: "autre") }
        let denied = try #require(URL(string: "x://auth?error=access_denied&state=abc"))
        #expect(throws: OAuthError.denied("access_denied")) { try OAuth.code(from: denied, expectedState: "abc") }
    }

    @Test func jetonsLusEtRenouvellementConserve() throws {
        let claims = Data(#"{"email":"Moi@Gmail.com"}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "=", with: "")
        let body = #"{"access_token":"A1","expires_in":3600,"refresh_token":"R1","id_token":"h.\#(claims).s"}"#
        let now = Date(timeIntervalSince1970: 1000)
        let first = try OAuth.tokens(from: Data(body.utf8), status: 200, provider: .google, previous: nil, now: now)
        #expect(first.email == "moi@gmail.com")
        #expect(first.expiresAt == now.addingTimeInterval(3600))
        // Google ne renvoie pas toujours de jeton de renouvellement : l'ancien reste.
        let again = try OAuth.tokens(from: Data(#"{"access_token":"A2","expires_in":3600}"#.utf8), status: 200,
                                     provider: .google, previous: first, now: now)
        #expect(again.refreshToken == "R1")
        #expect(again.email == "moi@gmail.com")
        #expect(throws: OAuthError.revoked) {
            try OAuth.tokens(from: Data(#"{"error":"invalid_grant"}"#.utf8), status: 400, provider: .google, previous: first)
        }
    }

    @Test func trousseauEtMotDePasse() async throws {
        let tokens = OAuthTokens(provider: .microsoft, accessToken: "A", refreshToken: "R",
                                 expiresAt: Date().addingTimeInterval(3600), email: "moi@outlook.fr")
        let stored = OAuthCredential.encode(tokens)
        let decoded = try #require(OAuthCredential.decode(stored))
        #expect(decoded.provider == .microsoft && decoded.accessToken == "A" && decoded.refreshToken == "R" && decoded.email == "moi@outlook.fr")
        #expect(try await OAuthCredential.resolve(stored, key: nil, store: nil) == "xoauth2:A")
        #expect(try await OAuthCredential.resolve("motdepasse", key: nil, store: nil) == "motdepasse")
    }

    @Test func chaineXOAUTH2() {
        #expect(OAuth.xoauth2Raw(user: "a@b.fr", accessToken: "T") == "user=a@b.fr\u{1}auth=Bearer T\u{1}\u{1}")
    }
}
