import Foundation

/// Une adresse proposée pendant la saisie d'un destinataire.
public struct ContactCandidate: Sendable, Hashable {
    public enum Source: Sendable, Hashable { case contacts, exchanged }
    public var name: String?
    public var email: String
    /// Étiquette de l'adresse dans Contacts (« Travail », « Domicile »…), déjà traduite.
    public var label: String?
    public var organization: String?
    public var source: Source

    public init(name: String?, email: String, label: String? = nil, organization: String? = nil, source: Source) {
        self.name = name
        self.email = email
        self.label = label
        self.organization = organization
        self.source = source
    }

    /// Ce qui part dans le champ : « Nom <adresse> », le nom entre guillemets s'il contient une virgule.
    public var formatted: String {
        guard let name, !name.isEmpty else { return email }
        let safe = name.contains(",") || name.contains(";") ? "\"\(name.replacingOccurrences(of: "\"", with: ""))\"" : name
        return "\(safe) <\(email)>"
    }
}

/// Classement des suggestions : début du nom, puis début d'un mot du nom ou de la société, puis début de l'adresse.
public enum ContactSuggest {
    public static let minimumLength = 2

    static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

    private static func words(_ s: String) -> [String] {
        fold(s).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Rang de la correspondance (plus petit = meilleur), nil sans correspondance.
    static func rank(_ candidate: ContactCandidate, query: String) -> Int? {
        let name = candidate.name.map(fold) ?? ""
        let email = fold(candidate.email)
        if !name.isEmpty, name.hasPrefix(query) { return 0 }
        if let name = candidate.name, words(name).contains(where: { $0.hasPrefix(query) }) { return 1 }
        if email.hasPrefix(query) { return 2 }
        if let org = candidate.organization, fold(org).hasPrefix(query) || words(org).contains(where: { $0.hasPrefix(query) }) { return 3 }
        if words(email.components(separatedBy: "@").first ?? "").contains(where: { $0.hasPrefix(query) }) { return 4 }
        return nil
    }

    /// Au plus `limit` adresses, sans celles déjà saisies ; une adresse connue de Contacts passe avant une simple adresse échangée.
    public static func suggestions(for query: String, in candidates: [ContactCandidate], excluding: Set<String> = [],
                                   limit: Int = 6) -> [ContactCandidate] {
        let q = fold(query.trimmingCharacters(in: .whitespaces))
        guard q.count >= minimumLength else { return [] }
        let skip = Set(excluding.map { $0.lowercased() })
        var best: [String: (candidate: ContactCandidate, rank: Int)] = [:]
        for candidate in candidates {
            let key = candidate.email.lowercased()
            guard !skip.contains(key), let rank = rank(candidate, query: q) else { continue }
            let score = rank * 2 + (candidate.source == .contacts ? 0 : 1)
            if let known = best[key], known.rank <= score { continue }
            best[key] = (candidate, score)
        }
        return best.values
            .sorted { a, b in
                if a.rank != b.rank { return a.rank < b.rank }
                let order = (a.candidate.name ?? a.candidate.email).localizedCaseInsensitiveCompare(b.candidate.name ?? b.candidate.email)
                // À nom égal, l'adresse départage : l'ordre ne dépend pas du hasard.
                return order == .orderedSame ? a.candidate.email < b.candidate.email : order == .orderedAscending
            }
            .prefix(limit).map(\.candidate)
    }
}
