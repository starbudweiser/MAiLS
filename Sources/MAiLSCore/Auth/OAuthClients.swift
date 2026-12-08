/// Identifiants des applis MAiLS inscrites chez Google (client de type iOS, mode test) et Microsoft Entra (client public).
/// Ils ne sont pas secrets : le client public n'a pas de mot de passe, la sécurité vient de PKCE.
/// Vides : la connexion par la page du fournisseur reste indisponible (marche à suivre : `docs/OAUTH.md`).
enum OAuthClients {
    static let google = "600292003497-p9a8mrlit0asng3cd41793bte02fmveb.apps.googleusercontent.com"
    static let microsoft = ""
}
