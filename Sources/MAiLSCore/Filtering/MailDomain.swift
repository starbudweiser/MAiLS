import Foundation

/// Domaines d'adresses et de liens : domaine « enregistrable », fournisseurs publics, marques souvent imitées.
public enum MailDomain {
    private static let secondLevel: Set<String> = [
        "co.uk", "org.uk", "ac.uk", "gov.uk", "com.au", "net.au", "co.jp", "co.nz", "com.br", "co.za", "com.mx",
        "com.ar", "co.in", "com.tr", "gouv.fr", "asso.fr", "com.es", "gov.it", "com.cn", "com.hk",
    ]

    /// Services d'adresses ouverts à tous : bloquer le domaine entier couperait des inconnus sans rapport.
    public static let publicProviders: Set<String> = [
        "gmail.com", "googlemail.com", "icloud.com", "me.com", "mac.com", "outlook.com", "outlook.fr", "hotmail.com",
        "hotmail.fr", "live.com", "live.fr", "msn.com", "yahoo.com", "yahoo.fr", "ymail.com", "aol.com", "proton.me",
        "protonmail.com", "gmx.com", "gmx.fr", "orange.fr", "wanadoo.fr", "free.fr", "sfr.fr", "neuf.fr", "laposte.net",
        "bbox.fr", "numericable.fr", "libero.it", "virgilio.it", "tiscali.it", "telefonica.net", "zoho.com", "yandex.com",
    ]

    /// Partie après le dernier `@`, en minuscules. `nil` sans domaine.
    public static func ofAddress(_ email: String) -> String? {
        guard let at = email.lastIndex(of: "@") else { return nil }
        let d = email[email.index(after: at)...].lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " >."))
        return d.isEmpty ? nil : d
    }

    /// `mail.exemple.co.uk` → `exemple.co.uk`.
    public static func registrable(_ host: String) -> String {
        let parts = host.lowercased().split(separator: ".").map(String.init)
        guard parts.count > 2 else { return parts.joined(separator: ".") }
        let lastTwo = parts.suffix(2).joined(separator: ".")
        return parts.suffix(secondLevel.contains(lastTwo) ? 3 : 2).joined(separator: ".")
    }

    /// Nom international déguisé (punycode) ou lettres hors ASCII.
    public static func isDisguised(_ host: String) -> Bool {
        host.split(separator: ".").contains { $0.lowercased().hasPrefix("xn--") } || !host.allSatisfy(\.isASCII)
    }

    public static func isIPAddress(_ host: String) -> Bool {
        if host.contains(":") { return true }  // IPv6
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        if parts.count == 4, parts.allSatisfy({ UInt8($0) != nil }) { return true }
        return !host.isEmpty && host.allSatisfy(\.isNumber)  // adresse écrite en un seul nombre
    }

    struct Brand: Sendable {
        /// Mots cherchés dans le nom affiché.
        let names: [String]
        /// Mot cherché dans un domaine imitateur (`nil` : trop courant pour être probant).
        let token: String?
        let domains: Set<String>
    }

    static let brands: [Brand] = [
        Brand(names: ["apple", "icloud"], token: "icloud", domains: ["apple.com", "icloud.com", "me.com", "mac.com"]),
        Brand(names: ["paypal"], token: "paypal", domains: ["paypal.com", "paypal.fr", "paypal.it", "paypal.es"]),
        Brand(names: ["la poste", "colissimo", "la banque postale"], token: "colissimo", domains: ["laposte.fr", "laposte.net", "laposte.info", "colissimo.fr", "labanquepostale.fr"]),
        Brand(names: ["chronopost"], token: "chronopost", domains: ["chronopost.fr", "chronopost.com"]),
        Brand(names: ["ameli", "assurance maladie"], token: "ameli", domains: ["ameli.fr", "assurance-maladie.fr"]),
        Brand(names: ["impots.gouv", "impôts.gouv", "service des impôts"], token: "impots", domains: ["impots.gouv.fr", "dgfip.finances.gouv.fr", "finances.gouv.fr"]),
        Brand(names: ["netflix"], token: "netflix", domains: ["netflix.com"]),
        Brand(names: ["amazon"], token: "amazon", domains: ["amazon.com", "amazon.fr", "amazon.it", "amazon.es", "amazon.co.uk", "amazon.de", "amazonses.com"]),
        Brand(names: ["microsoft"], token: "microsoft", domains: ["microsoft.com", "microsoftonline.com", "office.com"]),
        Brand(names: ["dhl"], token: nil, domains: ["dhl.com", "dhl.fr", "dhl.de", "dhl.it", "dhl.es"]),
        Brand(names: ["fedex"], token: "fedex", domains: ["fedex.com"]),
        Brand(names: ["crédit agricole", "credit agricole"], token: "credit-agricole", domains: ["credit-agricole.fr", "ca-technologies.fr"]),
        Brand(names: ["bnp paribas"], token: "bnpparibas", domains: ["bnpparibas.com", "bnpparibas.net", "bnpparibas.fr"]),
        Brand(names: ["société générale", "societe generale"], token: "societegenerale", domains: ["societegenerale.fr", "sg.fr", "societegenerale.com"]),
        Brand(names: ["caisse d'épargne", "caisse d'epargne"], token: "caisse-epargne", domains: ["caisse-epargne.fr"]),
    ]

    /// Domaine qui reprend le nom d'une marque sans lui appartenir (`paypal-securite.example`).
    static func imitatesBrand(_ host: String) -> Bool {
        let registrable = registrable(host)
        return brands.contains { brand in
            guard let token = brand.token, !brand.domains.contains(registrable) else { return false }
            // Mot entier entre points ou tirets : « ameli » ne doit pas accuser « amelie.fr ».
            let words = host.lowercased().split(whereSeparator: { $0 == "." || $0 == "-" }).map(String.init)
            let joined = host.lowercased()
            return token.contains("-") ? joined.contains(token) : words.contains(token)
        }
    }
}
