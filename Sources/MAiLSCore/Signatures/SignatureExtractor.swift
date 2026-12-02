import Foundation

/// Informations tirées d'un texte de signature, avec ce qui reste à vérifier. Tout se fait sur ce Mac.
public struct ExtractedSignature: Sendable, Equatable {
    public enum Field: String, Sendable, CaseIterable {
        case name, jobTitle, company, phone, mobile, email, website, address, legal
    }
    public struct Value: Sendable, Equatable {
        public var text: String
        public var doubtful: Bool
        public init(_ text: String, doubtful: Bool = false) {
            self.text = text
            self.doubtful = doubtful
        }
    }
    public var values: [Field: Value] = [:]
    public var networks: [SocialLink] = []
    public var source = ""

    public init() {}

    public var isUseful: Bool { values[.name] != nil && (values.count >= 2 || !networks.isEmpty) }

    /// Reporte les champs choisis dans un profil.
    public func apply(to profile: inout SignatureProfile, keeping fields: Set<Field>) {
        for (field, value) in values where fields.contains(field) {
            switch field {
            case .name: profile.name = value.text
            case .jobTitle: profile.jobTitle = value.text
            case .company: profile.company = value.text
            case .phone: profile.phone = value.text
            case .mobile: profile.mobile = value.text
            case .email: profile.email = value.text
            case .website: profile.website = value.text
            case .address: profile.address = value.text
            case .legal: profile.legal = value.text
            }
        }
        if !networks.isEmpty { profile.networks = networks }
    }
}

public enum SignatureExtractor {
    private static let closings = ["cordialement", "bien à vous", "bien a vous", "sincères salutations", "salutations", "à bientôt", "a bientot",
                                   "bonne journée", "best regards", "kind regards", "regards", "best", "cheers", "sincerely",
                                   "saludos", "un saludo", "atentamente", "cordiali saluti", "saluti", "distinti saluti"]
    private static let jobWords = ["directeur", "directrice", "responsable", "chef", "ingénieur", "développeur", "consultant", "gérant", "gérante",
                                   "président", "avocat", "associé", "designer", "architecte", "chargé", "assistant", "fondateur", "fondatrice",
                                   "manager", "director", "engineer", "developer", "founder", "owner", "lawyer", "partner", "officer", "head of",
                                   "gerente", "ingeniero", "vidéaste", "vidéograph", "videograph", "photograph", "graphiste", "réalisateur", "réalisatrice", "monteur", "direttore", "responsabile", "ceo", "cto", "artiste", "journaliste", "professeur", "docteur"]
    private static let legalWords = ["environnement", "imprimer", "confidentiel", "destinataire", "confidential", "intended recipient",
                                     "environment before", "riservat", "confidencial", "pièces jointes"]
    private static let companyWords = ["sas", "sarl", "sa", "eurl", "inc", "ltd", "gmbh", "srl", "agency", "agence", "studio", "atelier", "cabinet", "group", "groupe", "association"]

    /// Le bloc de signature à la fin d'un message : après `-- `, sinon après la dernière formule de politesse.
    public static func block(in body: String) -> String? {
        var lines = body.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        // La citation d'un message précédent n'est pas notre signature.
        if let quote = lines.firstIndex(where: { line in
            let t = line.trimmingCharacters(in: .whitespaces)
            return t.hasPrefix(">") || t.hasPrefix("-----") || (t.hasSuffix(":") && (t.hasPrefix("Le ") || t.hasPrefix("On ")))
        }) {
            lines = Array(lines[..<quote])
        }
        var start: Int?
        if let dashes = lines.lastIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "--" }) {
            start = dashes + 1
        } else if let closing = lines.lastIndex(where: { line in
            let t = line.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " \t,.!"))
            return closings.contains(t)
        }) {
            start = closing + 1
        }
        guard let start, start < lines.count else { return nil }
        let block = lines[start...].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard block.count >= 2, block.count <= 18 else { return nil }
        return block.joined(separator: "\n")
    }

    public static func extract(_ text: String) -> ExtractedSignature {
        var out = ExtractedSignature()
        out.source = text
        var rest: [String] = []
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.phoneNumber.rawValue | NSTextCheckingResult.CheckingType.address.rawValue)
        var seenNetworks = Set<SocialNetwork>()

        for raw in text.components(separatedBy: .newlines) {
            // Les barres pleine chasse ou de tableau servent aussi de séparateurs.
            var line = raw.replacingOccurrences(of: "｜", with: "|").replacingOccurrences(of: "│", with: "|")
                .replacingOccurrences(of: "∣", with: "|").trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, line != "--" else { continue }
            if legalWords.contains(where: line.lowercased().contains) {
                out.values[.legal] = .init(line)
                continue
            }
            var used = false
            for match in matches("[A-Z0-9._%+-]+@[A-Z0-9.-]+\\.[A-Z]{2,}", in: line) {
                if out.values[.email] == nil { out.values[.email] = .init(match.lowercased()) }
                line = line.replacingOccurrences(of: match, with: " ")
                used = true
            }
            for match in matches("(?:https?://)?(?:www\\.)?[A-Z0-9-]+(?:\\.[A-Z0-9-]+)*\\.(?:com|fr|net|org|io|eu|co|uk|it|es|de|be|ch|app|example|me|studio)(?:/[^\\s|<>\"']*)?", in: line) {
                if let network = SocialNetwork.detect(match) {
                    if seenNetworks.insert(network).inserted { out.networks.append(SocialLink(network: network, url: match)) }
                } else if out.values[.website] == nil {
                    out.values[.website] = .init(match)
                }
                line = line.replacingOccurrences(of: match, with: " ")
                used = true
            }
            // L'adresse d'abord : « Bât 113 - 06200 » ne doit pas passer pour un numéro.
            let segments = line.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            var postal: [String] = []
            var others: [String] = []
            for segment in segments {
                if looksPostal(segment), !looksPhone(segment) { postal.append(segment) } else { others.append(segment) }
            }
            if !postal.isEmpty {
                let text = postal.joined(separator: ", ").trimmingCharacters(in: CharacterSet(charactersIn: " ,·-"))
                out.values[.address] = .init(out.values[.address].map { $0.text + ", " + text } ?? text)
                line = others.joined(separator: " | ")
                used = true
            }
            if let detector, !line.isEmpty {
                let range = NSRange(line.startIndex..., in: line)
                let found = detector.matches(in: line, range: range)
                if postal.isEmpty, found.contains(where: { $0.resultType == .address }), !looksPhone(line) {
                    out.values[.address] = .init(line.trimmingCharacters(in: CharacterSet(charactersIn: " |·-")))
                    continue
                }
                var previous = line.startIndex
                for match in found where match.resultType == .phoneNumber {
                    guard let r = Range(match.range, in: line) else { continue }
                    // L'étiquette d'un numéro est le texte qui le sépare du précédent (« Cell. », « Fixe : »).
                    let label = previous <= r.lowerBound ? line[previous..<r.lowerBound].lowercased() : ""
                    previous = r.upperBound
                    for part in String(line[r]).components(separatedBy: "/") {
                        addPhone(part.trimmingCharacters(in: .whitespaces), label: label + " " + part.lowercased(), into: &out)
                    }
                    used = true
                }
            }
            if !used {
                if out.values[.address] == nil, line.range(of: "\\b\\d{5}\\b", options: .regularExpression) != nil {
                    out.values[.address] = .init(line, doubtful: true)
                } else {
                    rest.append(line)
                }
            }
        }
        readIdentity(rest, into: &out)
        return out
    }

    /// Une voie numérotée, ou un code postal suivi d'une ville.
    private static func looksPostal(_ text: String) -> Bool {
        let street = "rue|avenue|av\\.|boulevard|bd|chemin|corniche|place|impasse|allée|allee|route|cours|quai|promenade|street|road|calle|via|viale|piazza|avenida"
        return !matches("\\b\\d{1,4}\\s*(?:bis|ter)?,?\\s+(?:\\p{L}+\\s+)?(?:\(street))(?![\\p{L}])", in: text).isEmpty
            || !matches("\\b(?:\(street))\\s+[^|]{2,40}?,?\\s+\\d{1,4}\\b", in: text).isEmpty
            || text.range(of: "\\b\\d{5}\\s+\\p{Lu}\\p{L}+", options: .regularExpression) != nil
    }

    private static func looksPhone(_ text: String) -> Bool {
        !matches("\\+\\s?\\d{2}|\\b(?:tél|tel|cell|mob|port|fixe|home|phone|fax)\\b|\\b0\\d(?:[ .]?\\d{2}){4}\\b", in: text).isEmpty
    }

    private static func addPhone(_ number: String, label: String, into out: inout ExtractedSignature) {
        // « +33 (0)6… » : le zéro entre parenthèses ne compte pas.
        var digits = number.replacingOccurrences(of: "(0)", with: "").filter(\.isNumber)
        guard digits.count >= 8, !label.contains("fax") else { return }
        if digits.hasPrefix("00") { digits.removeFirst(2) }
        let mobileLabel = ["mob", "port", "cell", "gsm", "móvil", "movil"].contains(where: label.contains)
        let fixedLabel = ["fixe", "fisso", "fijo", "home", "domicile", "bureau", "office", "landline", "standard"].contains(where: label.contains)
        let mobileNumber = ["06", "07", "336", "337"].contains(where: digits.hasPrefix)
        let mobile = mobileLabel || (!fixedLabel && mobileNumber)
        let field: ExtractedSignature.Field = mobile ? .mobile : .phone
        if out.values[field] == nil { out.values[field] = .init(number) }
        else if out.values[mobile ? .phone : .mobile] == nil { out.values[mobile ? .phone : .mobile] = .init(number, doubtful: true) }
    }

    private static func readIdentity(_ lines: [String], into out: inout ExtractedSignature) {
        // « Directrice artistique - ATELIER NORD », « Prénom NOM | Fonction » : plusieurs informations par ligne.
        var parts = lines.flatMap { line in
            line.replacingOccurrences(of: " – ", with: "|").replacingOccurrences(of: " - ", with: "|")
                .replacingOccurrences(of: " · ", with: "|").split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        }.filter { $0.count > 1 && $0.count <= 70 }
        if let index = parts.firstIndex(where: { part in
            let words = part.split(separator: " ")
            return (2...5).contains(words.count) && part.count <= 40 && words.allSatisfy { $0.first?.isUppercase == true }
                && !jobWords.contains(where: part.lowercased().contains) && !isCompany(part)
        }) {
            out.values[.name] = .init(parts.remove(at: index))
        } else if !parts.isEmpty, parts[0].count <= 40 {
            out.values[.name] = .init(parts.removeFirst(), doubtful: true)
        }
        var others: [String] = []
        for part in parts {
            if out.values[.jobTitle] == nil, jobWords.contains(where: part.lowercased().contains) { out.values[.jobTitle] = .init(part) }
            else { others.append(part) }
        }
        // Un surnom reprenant le prénom n'est pas une société.
        if let first = out.values[.name]?.text.split(separator: " ").first.map(String.init) {
            others.removeAll { $0.range(of: first, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil }
        }
        if let company = others.first(where: isCompany) ?? others.first {
            out.values[.company] = .init(company == company.uppercased() ? company.capitalized : company, doubtful: true)
        }
    }

    private static func isCompany(_ line: String) -> Bool {
        let words = Set(line.lowercased().split { !$0.isLetter }.map(String.init))
        return companyWords.contains(where: words.contains)
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
        return re.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }

    /// Les signatures distinctes d'une série de messages, de la plus fréquente à la moins fréquente.
    public static func variants(in bodies: [String], limit: Int = 3) -> [(signature: ExtractedSignature, count: Int)] {
        var counts: [String: (text: String, count: Int)] = [:]
        for body in bodies {
            guard let block = block(in: body) else { continue }
            let key = block.lowercased().filter { !$0.isWhitespace }
            counts[key] = (counts[key]?.text ?? block, (counts[key]?.count ?? 0) + 1)
        }
        return counts.values.sorted { ($0.count, $0.text.count) > ($1.count, $1.text.count) }
            .map { (extract($0.text), $0.count) }
            .filter { $0.0.isUseful }
            .prefix(limit).map { $0 }
    }

    // MARK: Fichiers

    /// Signature d'Apple Mail (`.mailsignature`), `.eml`, `.html`, `.vcf` ou texte.
    public static func read(file data: Data, extension ext: String) -> ExtractedSignature? {
        let kind = ext.lowercased()
        if kind == "vcf" { return vcard(data) }
        let text: String
        if kind == "mailsignature" || kind == "eml" {
            let parsed = MIMEParser.parse([UInt8](data))
            let body = parsed.html.isEmpty ? parsed.plainText : HTMLText.convert(parsed.html).text + "\n" + links(in: parsed.html)
            text = kind == "eml" ? (block(in: parsed.plainText.isEmpty ? body : parsed.plainText) ?? body) : body
        } else {
            guard let raw = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { return nil }
            text = kind == "html" || kind == "htm" ? HTMLText.convert(raw).text + "\n" + links(in: raw) : raw
        }
        let found = extract(text)
        return found.values.isEmpty && found.networks.isEmpty ? nil : found
    }

    /// Adresses des réseaux cachées derrière des icônes.
    static func links(in html: String) -> String {
        matches("https?://[^\\s\"'<>]+", in: html).filter { SocialNetwork.detect($0) != nil }.joined(separator: "\n")
    }

    static func vcard(_ data: Data) -> ExtractedSignature? {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { return nil }
        var out = ExtractedSignature()
        out.source = text
        for line in text.replacingOccurrences(of: "\r\n ", with: "").components(separatedBy: .newlines) {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let head = line[..<colon].uppercased()
            let value = String(line[line.index(after: colon)...]).replacingOccurrences(of: "\\,", with: ",").trimmingCharacters(in: .whitespaces)
            guard !value.isEmpty else { continue }
            let key = head.split(separator: ";").first.map { String($0.split(separator: ".").last ?? $0) } ?? ""
            switch key {
            case "FN": out.values[.name] = .init(value)
            case "TITLE": out.values[.jobTitle] = .init(value)
            case "ORG": out.values[.company] = .init(value.split(separator: ";").first.map(String.init) ?? value)
            case "EMAIL": out.values[.email] = .init(value.lowercased())
            case "TEL": out.values[head.contains("CELL") ? .mobile : .phone] = .init(value.replacingOccurrences(of: "tel:", with: ""))
            case "URL":
                if let network = SocialNetwork.detect(value) { out.networks.append(SocialLink(network: network, url: value)) }
                else { out.values[.website] = .init(value) }
            case "ADR": out.values[.address] = .init(value.split(separator: ";").map(String.init).joined(separator: ", "))
            default: break
            }
        }
        return out.values.isEmpty ? nil : out
    }
}
