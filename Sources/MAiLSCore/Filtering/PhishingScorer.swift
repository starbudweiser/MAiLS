import Foundation

/// Résultats d'authentification posés par le serveur de réception (RFC 8601).
/// Seuls les **échecs** comptent : un en-tête « tout va bien » forgé par l'expéditeur ne blanchit donc rien.
public struct AuthResults: Sendable, Equatable {
    public var spfFailed = false
    public var dkimFailed = false
    public var dmarcFailed = false

    public init(spfFailed: Bool = false, dkimFailed: Bool = false, dmarcFailed: Bool = false) {
        self.spfFailed = spfFailed
        self.dkimFailed = dkimFailed
        self.dmarcFailed = dmarcFailed
    }

    /// Domaines dont on accepte le verdict, d'après le serveur IMAP du compte.
    public static func trustedServers(forHost host: String) -> Set<String> {
        let own = MailDomain.registrable(host)
        return ["me.com", "icloud.com", "apple.com", "mac.com"].contains(own) ? ["me.com", "icloud.com", "apple.com"] : [own]
    }

    /// `values` : les en-têtes `Authentication-Results`, dans l'ordre du message (le serveur de réception écrit en haut).
    public static func parse(_ values: [String], trusted: Set<String>) -> AuthResults {
        var first: [String: String] = [:]
        for value in values {
            let parts = value.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            guard let server = parts.first?.split(separator: " ").first,
                  trusted.contains(MailDomain.registrable(String(server))) else { continue }
            for part in parts.dropFirst() {
                guard let word = part.split(separator: " ").first else { continue }
                let pair = word.split(separator: "=", maxSplits: 1).map(String.init)
                if pair.count == 2, first[pair[0]] == nil { first[pair[0]] = pair[1] }
            }
        }
        return AuthResults(spfFailed: first["spf"] == "fail", dkimFailed: first["dkim"] == "fail", dmarcFailed: first["dmarc"] == "fail")
    }

    /// Forme courte stockée en base.
    var stored: String {
        [spfFailed ? "spf" : nil, dkimFailed ? "dkim" : nil, dmarcFailed ? "dmarc" : nil].compactMap { $0 }.joined(separator: ",")
    }

    init(stored: String) {
        let parts = Set(stored.split(separator: ",").map(String.init))
        self.init(spfFailed: parts.contains("spf"), dkimFailed: parts.contains("dkim"), dmarcFailed: parts.contains("dmarc"))
    }
}

/// Une raison affichable : un code (traduit par l'interface) et ses valeurs.
public struct PhishingReason: Sendable, Equatable, Codable {
    public enum Code: String, Sendable, Codable {
        case authFailed, nameAddressMismatch, brandMismatch, disguisedDomain, imitationDomain, replyToElsewhere
        case pressingSubject, firstContact, linkMismatch, ipLink, disguisedLink, imitationLink, riskyAttachment
    }
    public var code: Code
    public var values: [String]
    public var points: Int

    public init(_ code: Code, _ values: [String] = [], points: Int) {
        self.code = code
        self.values = values
        self.points = points
    }
}

/// Règles d'hameçonnage : chaque indice vaut des points et se justifie. Pur et sans réseau.
public enum PhishingScorer {
    /// À partir de ce total, le message est signalé.
    public static let suspectThreshold = 4
    /// À partir de ce total, **et** avec un échec d'authentification, le cas est tenu pour certain.
    public static let certainThreshold = 7

    public static func isSuspect(_ reasons: [PhishingReason]) -> Bool { score(reasons) >= suspectThreshold }
    public static func isCertain(_ reasons: [PhishingReason]) -> Bool {
        score(reasons) >= certainThreshold && reasons.contains { $0.code == .authFailed }
    }
    public static func score(_ reasons: [PhishingReason]) -> Int { reasons.reduce(0) { $0 + $1.points } }

    private static let pressing = [
        "urgent", "suspendu", "suspension", "bloqué", "bloque", "vérifiez", "verifiez", "paiement", "impayé", "en attente",
        "dernier avertissement", "dernier rappel", "action requise", "mot de passe", "sous 24", "verify", "suspended",
        "locked", "payment", "action required", "password", "final notice", "urgente", "verifica", "sospeso", "pagamento",
        "verifique", "suspendida", "pago pendiente",
    ]

    /// Indices lisibles dans les en-têtes.
    public static func headerReasons(
        fromName: String?, fromEmail: String?, replyTo: String?, subject: String, auth: AuthResults, firstContact: Bool
    ) -> [PhishingReason] {
        var reasons: [PhishingReason] = []
        let domain = fromEmail.flatMap(MailDomain.ofAddress)
        if auth.dmarcFailed {
            reasons.append(.init(.authFailed, ["DMARC"], points: 4))
        } else if auth.spfFailed, auth.dkimFailed {
            reasons.append(.init(.authFailed, ["SPF, DKIM"], points: 3))
        }
        if let domain, let name = fromName {
            let lower = name.lowercased()
            // Un nom affiché qui contient une autre adresse que la vraie.
            if let shown = lower.split(whereSeparator: { " <>()\"'".contains($0) }).first(where: { $0.contains("@") }),
               let shownDomain = MailDomain.ofAddress(String(shown)),
               MailDomain.registrable(shownDomain) != MailDomain.registrable(domain) {
                reasons.append(.init(.nameAddressMismatch, [String(shown), domain], points: 4))
            }
            let words = " " + lower.split(whereSeparator: { !$0.isLetter && $0 != "'" && $0 != "." }).joined(separator: " ") + " "
            if MailDomain.brands.contains(where: { brand in
                brand.names.contains { words.contains(" \($0) ") } && !brand.domains.contains(MailDomain.registrable(domain))
            }), !MailDomain.publicProviders.contains(domain) || lower.split(separator: " ").count <= 3 {
                reasons.append(.init(.brandMismatch, [name, domain], points: 3))
            }
        }
        if let domain {
            if MailDomain.isDisguised(domain) { reasons.append(.init(.disguisedDomain, [domain], points: 3)) }
            if MailDomain.imitatesBrand(domain) { reasons.append(.init(.imitationDomain, [domain], points: 3)) }
            if let reply = replyTo.flatMap(MailDomain.ofAddress), MailDomain.registrable(reply) != MailDomain.registrable(domain) {
                reasons.append(.init(.replyToElsewhere, [reply], points: 1))
            }
        }
        let lowerSubject = subject.lowercased()
        let isPressing = pressing.contains { lowerSubject.contains($0) }
        if isPressing { reasons.append(.init(.pressingSubject, points: 1)) }
        // Un premier message n'est un indice que s'il s'ajoute à autre chose.
        if firstContact, !reasons.isEmpty { reasons.append(.init(.firstContact, points: 1)) }
        return reasons
    }

    private static let dangerous: Set<String> = [
        "exe", "scr", "com", "pif", "bat", "cmd", "vbs", "js", "jse", "wsf", "hta", "jar", "app", "pkg", "dmg", "command",
        "scpt", "msi", "ps1", "lnk", "iso", "img",
    ]
    private static let pageLike: Set<String> = ["html", "htm", "shtml", "xhtml", "svg"]

    /// Indices lisibles dans le corps : liens et pièces jointes.
    public static func bodyReasons(links: [HTMLText.Link], attachments: [String]) -> [PhishingReason] {
        var found: [PhishingReason.Code: PhishingReason] = [:]
        for link in links {
            guard let url = URL(string: link.url), let scheme = url.scheme?.lowercased(), scheme.hasPrefix("http"),
                  let host = url.host(percentEncoded: false)?.lowercased() else { continue }
            if let shown = shownHost(link.label), MailDomain.registrable(shown) != MailDomain.registrable(host) {
                found[.linkMismatch] = .init(.linkMismatch, [shown, host], points: 3)
            }
            if MailDomain.isIPAddress(host) { found[.ipLink] = .init(.ipLink, [host], points: 3) }
            if MailDomain.isDisguised(host) { found[.disguisedLink] = .init(.disguisedLink, [host], points: 3) }
            if MailDomain.imitatesBrand(host) { found[.imitationLink] = .init(.imitationLink, [host], points: 3) }
        }
        for name in attachments {
            let ext = (name as NSString).pathExtension.lowercased()
            if dangerous.contains(ext) { found[.riskyAttachment] = .init(.riskyAttachment, [name], points: 4); break }
            if pageLike.contains(ext) { found[.riskyAttachment] = .init(.riskyAttachment, [name], points: 3) }
        }
        return found.values.sorted { ($0.points, $1.code.rawValue) > ($1.points, $0.code.rawValue) }
    }

    /// Le domaine qu'un libellé de lien prétend montrer (`www.laposte.fr/suivi` → `www.laposte.fr`).
    static func shownHost(_ label: String) -> String? {
        let text = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty, !text.contains(" "), !text.contains("@") else { return nil }
        let bare = text.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "")
        guard let host = bare.split(whereSeparator: { "/?#:".contains($0) }).first.map(String.init) else { return nil }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } }),
              let tld = parts.last, tld.count >= 2, tld.allSatisfy(\.isLetter) else { return nil }
        // Un nom de fichier (« facture.pdf ») n'est pas une adresse.
        if ["pdf", "doc", "docx", "jpg", "png", "zip", "html", "htm", "xls", "xlsx"].contains(String(tld)), !text.hasPrefix("http") { return nil }
        return host
    }
}
