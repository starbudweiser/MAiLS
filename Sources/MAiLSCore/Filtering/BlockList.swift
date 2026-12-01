import Foundation

/// Que faire des messages d'un expéditeur bloqué. Jamais de suppression définitive.
public enum BlockAction: String, Sendable, CaseIterable {
    case junk, trash
}

public enum BlockSource: String, Sendable {
    case manual = "mails"
    case apple
}

/// Une adresse (`a@b.fr`) ou un domaine entier (`@b.fr`) bloqué.
public struct BlockedSender: Sendable, Equatable, Identifiable {
    public var pattern: String
    public var name: String?
    public var source: BlockSource
    public var action: BlockAction
    public var createdAt: Int64
    public var id: String { pattern }

    public init(pattern: String, name: String? = nil, source: BlockSource = .manual, action: BlockAction = .junk, createdAt: Int64 = 0) {
        self.pattern = pattern
        self.name = name
        self.source = source
        self.action = action
        self.createdAt = createdAt
    }

    /// Forme normalisée d'une saisie : adresse, `@domaine` ou domaine seul. `nil` si inutilisable ou trop large
    /// (un fournisseur ouvert à tous ne se bloque pas en entier).
    public static func normalize(_ input: String) -> String? {
        var text = input.trimmingCharacters(in: CharacterSet(charactersIn: " \t\r\n<>\"',;")).lowercased()
        if text.hasPrefix("mailto:") { text.removeFirst(7) }
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        let parts = text.split(separator: "@", omittingEmptySubsequences: false)
        let (local, domain): (Substring, Substring)
        switch parts.count {
        case 1: (local, domain) = ("", parts[0])
        case 2: (local, domain) = (parts[0], parts[1])
        default: return nil
        }
        guard domain.contains("."), !domain.hasPrefix("."), !domain.hasSuffix(".") else { return nil }
        if local.isEmpty, MailDomain.publicProviders.contains(String(domain)) { return nil }
        return local + "@" + domain
    }

    /// Recherche rapide parmi des motifs : adresse exacte, puis domaine et domaines parents.
    public static func match(_ email: String, in blocked: [String: BlockedSender]) -> BlockedSender? {
        let address = email.lowercased()
        if let exact = blocked[address] { return exact }
        guard var domain = MailDomain.ofAddress(address) else { return nil }
        while domain.contains(".") {
            if let found = blocked["@" + domain] { return found }
            guard let dot = domain.firstIndex(of: ".") else { break }
            domain = String(domain[domain.index(after: dot)...])
        }
        return nil
    }
}

/// Reprise des expéditeurs bloqués d'Apple. Les formats ne sont pas documentés : tout écart fait échouer l'import
/// plutôt que de deviner. Les fichiers ne sont que lus.
public enum AppleBlockImport {
    public struct Result: Sendable, Equatable {
        public var addresses: [String] = []
        public var phoneNumbers = 0
        public var fromRules = false
        public init() {}
    }

    public enum Failure: Error, Equatable {
        case unreadable
        case unknownFormat
    }

    /// Accepte la liste de blocage (`com.apple.cmfsyncagent.plist`) ou les règles de Mail (`SyncedRules.plist`).
    public static func read(_ data: Data) throws -> Result {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) else { throw Failure.unreadable }
        if let root = plist as? [String: Any],
           let store = root["__kCMFBlockListStoreTopLevelKey"] as? [String: Any],
           let items = store["__kCMFBlockListStoreArrayKey"] as? [[String: Any]] {
            var result = Result()
            var seen = Set<String>()
            for item in items {
                if let email = (item["__kCMFItemEmailUnformattedKey"] ?? item["__kCMFItemEmailUnformattedIDKey"]) as? String {
                    if let pattern = BlockedSender.normalize(email), seen.insert(pattern).inserted { result.addresses.append(pattern) }
                } else if item.keys.contains(where: { $0.hasPrefix("__kCMFItemPhoneNumber") }) {
                    result.phoneNumbers += 1
                }
            }
            return result
        }
        if let rules = plist as? [[String: Any]], rules.allSatisfy({ $0["Criteria"] != nil || $0["RuleName"] != nil }) {
            var result = Result()
            result.fromRules = true
            var seen = Set<String>()
            for rule in rules {
                guard discards(rule), let criteria = rule["Criteria"] as? [[String: Any]], !criteria.isEmpty else { continue }
                // Une règle qui exige plusieurs conditions à la fois ne désigne pas un expéditeur à elle seule.
                if criteria.count > 1, (rule["AllCriteriaMustBeSatisfied"] as? Bool) != false { continue }
                for criterion in criteria where (criterion["Header"] as? String)?.lowercased() == "from" {
                    guard let expression = criterion["Expression"] as? String, expression.contains("@"),
                          let pattern = BlockedSender.normalize(expression), seen.insert(pattern).inserted else { continue }
                    result.addresses.append(pattern)
                }
            }
            return result
        }
        throw Failure.unknownFormat
    }

    /// La règle jette-t-elle le message (suppression, corbeille ou indésirables) ?
    private static func discards(_ rule: [String: Any]) -> Bool {
        if rule["Deletes"] as? Bool == true { return true }
        guard rule["ShouldTransferMessage"] as? Bool == true,
              let target = ((rule["MailboxURL"] ?? rule["CopyToMailboxURL"]) as? String)?.removingPercentEncoding?.lowercased()
        else { return false }
        let last = target.split(separator: "/").last.map(String.init) ?? ""
        return ["junk", "spam", "indésirable", "trash", "corbeille", "deleted messages", "pourriel"].contains { last.contains($0) }
    }
}
