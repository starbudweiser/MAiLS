import Foundation

/// Ce qu'on retient d'un message pour apprendre le classement : expéditeur, domaine, liste, mots de l'objet.
public struct SortSample: Sendable, Equatable {
    public var sender: String?
    public var listID: String?
    public var subject: String

    public init(sender: String?, listID: String?, subject: String) {
        self.sender = sender?.lowercased()
        self.listID = listID?.lowercased()
        self.subject = subject
    }

    public init(_ headers: ParsedHeaders) {
        self.init(sender: headers.from?.email, listID: headers.listID, subject: headers.subject)
    }

    /// Les messageries grand public ne disent rien sur le classement : leur domaine est ignoré.
    private static let publicDomains: Set<String> = [
        "gmail.com", "icloud.com", "me.com", "mac.com", "outlook.com", "hotmail.com", "hotmail.fr", "live.com", "live.fr",
        "yahoo.com", "yahoo.fr", "orange.fr", "wanadoo.fr", "free.fr", "sfr.fr", "laposte.net", "proton.me", "protonmail.com", "aol.com",
    ]
    private static let stopWords: Set<String> = [
        "pour", "avec", "dans", "votre", "vous", "nous", "notre", "cette", "plus", "tout", "sans", "sont", "mais",
        "your", "with", "from", "this", "that", "have", "will", "para", "como", "della", "sono",
    ]

    public var features: [String] {
        var out: [String] = []
        if let sender, sender.contains("@") {
            out.append("s:" + sender)
            if let domain = sender.split(separator: "@").last.map(String.init), !Self.publicDomains.contains(domain) { out.append("d:" + domain) }
        }
        if let listID { out.append("l:" + listID) }
        let words = subject.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .split { !$0.isLetter }.map(String.init).filter { $0.count >= 4 && !Self.stopWords.contains($0) }
        var seen = Set<String>()
        out += words.filter { seen.insert($0).inserted }.prefix(8).map { "w:" + $0 }
        return out
    }
}

/// Un dossier proposé, avec sa raison.
public struct SortSuggestion: Sendable, Equatable {
    public enum Reason: Sendable, Equatable {
        case sender(Int), list, domain(String), word(String)
    }
    public var folder: String
    public var confidence: Double
    public var reason: Reason
}

public enum FolderSorter {
    static let threshold = 0.12

    /// `counts[caractéristique][dossier]` : combien de messages de ce dossier la portent (dossiers proposables seulement).
    public static func suggest(features: [String], counts: [String: [String: Int]], limit: Int = 3) -> [SortSuggestion] {
        struct Part { var score: Double; var reason: SortSuggestion.Reason }
        var parts: [String: [String: Part]] = [:]  // dossier → genre → meilleur indice
        for feature in features {
            guard let byFolder = counts[feature] else { continue }
            let total = byFolder.values.reduce(0, +)
            let kind = String(feature.prefix(1)), value = String(feature.dropFirst(2))
            for (folder, n) in byFolder where n > 0 {
                let share = Double(n) / Double(total)
                let sure = Double(n) / Double(n + 1)  // un seul exemple pèse peu
                let part: Part = switch kind {
                case "s": Part(score: 0.95 * share * sure, reason: .sender(n))
                case "l": Part(score: 0.85 * share * sure, reason: .list)
                case "d": Part(score: 0.5 * share * sure, reason: .domain(value))
                // Un mot ne compte que s'il est vraiment attaché à un dossier.
                default: Part(score: 0.35 * share * share * Double(n) / Double(n + 3), reason: .word(value))
                }
                if part.score > parts[folder, default: [:]][kind]?.score ?? 0 { parts[folder, default: [:]][kind] = part }
            }
        }
        let all = parts.map { folder, kinds -> SortSuggestion in
            let confidence = 1 - kinds.values.reduce(1.0) { $0 * (1 - $1.score) }
            let reason = kinds.values.max { $0.score < $1.score }?.reason ?? .list
            return SortSuggestion(folder: folder, confidence: confidence, reason: reason)
        }
        return Array(all.filter { $0.confidence >= threshold }
            .sorted { $0.confidence != $1.confidence ? $0.confidence > $1.confidence : $0.folder < $1.folder }
            .prefix(limit))
    }
}
