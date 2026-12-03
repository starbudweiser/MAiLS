import Foundation

/// Les colonnes du Tableau, dans l'ordre affiché.
public enum BoardLane: String, CaseIterable, Sendable, Codable {
    case answer, read, waiting, done
}

/// Ce que MAiLS sait d'un message sans le lire en entier : assez pour proposer une colonne.
public struct ModeMessage: Sendable, Equatable, Identifiable {
    public var folderID: Int64
    public var uid: UInt32
    public var messageID: String?
    public var inReplyTo: String?
    public var threadID: String?
    public var subject: String
    public var fromName: String?
    public var fromEmail: String?
    public var toText: String?
    public var sentAt: Int64
    public var flags: MessageFlags
    public var verdict: Verdict
    public var bulk: Bool
    /// Rôle du dossier : `inbox`, `sent` ou `archive`.
    public var role: String
    public var attachmentCount: Int

    public init(folderID: Int64, uid: UInt32, messageID: String? = nil, inReplyTo: String? = nil, threadID: String? = nil,
                subject: String, fromName: String? = nil, fromEmail: String? = nil, toText: String? = nil, sentAt: Int64,
                flags: MessageFlags = [], verdict: Verdict = .normal, bulk: Bool = false, role: String = "inbox", attachmentCount: Int = 0) {
        self.folderID = folderID
        self.uid = uid
        self.messageID = messageID
        self.inReplyTo = inReplyTo
        self.threadID = threadID
        self.subject = subject
        self.fromName = fromName
        self.fromEmail = fromEmail
        self.toText = toText
        self.sentAt = sentAt
        self.flags = flags
        self.verdict = verdict
        self.bulk = bulk
        self.role = role
        self.attachmentCount = attachmentCount
    }

    public var id: String { "\(folderID)/\(uid)" }

    public var summary: MessageSummary {
        var summary = MessageSummary(uid: uid, subject: subject, fromName: fromName, fromEmail: fromEmail, toText: toText,
                                     sentAt: sentAt, flags: flags, verdict: verdict, folderID: folderID)
        summary.threadID = threadID
        return summary
    }
}

public enum ModeRules {
    /// Délai après lequel un message envoyé sans réponse est « En attente ».
    public static let waitingAfter: Int64 = 2 * 86_400
    /// Durée pendant laquelle un message traité reste dans « Fait ».
    public static let doneFor: Int64 = 7 * 86_400
    /// Au-delà, le Tableau ne propose plus rien.
    public static let boardSpan: Int64 = 30 * 86_400

    /// Adresse qui n'attend pas de réponse : envois automatiques et lettres.
    public static func isAutomatic(_ email: String?) -> Bool {
        guard let local = email?.lowercased().split(separator: "@").first else { return false }
        let compact = local.filter { $0.isLetter || $0.isNumber }
        return ["noreply", "donotreply", "nepasrepondre", "nereplypas", "nonrispondere", "noresponder", "notification",
                "newsletter", "mailerdaemon", "postmaster"].contains { compact.contains($0) }
    }

    public static func looksLikeInvoice(_ subject: String) -> Bool {
        let folded = subject.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let words = Set(folded.split { !$0.isLetter }.map(String.init))
        return !words.isDisjoint(with: ["facture", "invoice", "factura", "fattura", "recu", "receipt", "recibo", "ricevuta"])
    }

    /// Courrier à lire plutôt qu'à traiter comme une conversation : publicité, envoi de masse ou automatique.
    public static func isImpersonal(_ message: ModeMessage) -> Bool {
        message.verdict == .ad || message.bulk || isAutomatic(message.fromEmail)
    }

    /// Colonne proposée pour le dernier message d'une conversation ; `nil` : il n'a pas sa place au tableau.
    /// `mine` : c'est nous qui l'avons écrit.
    public static func lane(for latest: ModeMessage, mine: Bool, now: Int64) -> BoardLane? {
        let age = now - latest.sentAt
        guard latest.verdict != .suspect, age <= boardSpan else { return nil }
        if mine {
            if age >= waitingAfter { return .waiting }
            return latest.inReplyTo != nil ? .done : nil
        }
        if latest.flags.contains(.answered) || latest.role == "archive" { return age <= doneFor ? .done : nil }
        if isImpersonal(latest) || looksLikeInvoice(latest.subject) { return .read }
        return .answer
    }

    /// Le choix de l'utilisateur prime ; « Fait » finit par disparaître.
    public static func lane(for latest: ModeMessage, mine: Bool, chosen: BoardLane?, now: Int64) -> BoardLane? {
        guard let chosen else { return lane(for: latest, mine: mine, now: now) }
        if chosen == .done, now - latest.sentAt > boardSpan { return nil }
        return chosen
    }

    /// Le texte sans la signature ni ce qui est repris du message précédent (lignes « > », « Le … a écrit : », transferts).
    public static func withoutQuotes(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        var kept: [String] = []
        for (index, line) in lines.enumerated() {
            let bare = line.trimmingCharacters(in: .whitespaces)
            // « -- » seul annonce la signature : elle ne fait pas partie de l'échange.
            if bare == "--", !kept.isEmpty { break }
            if startsQuotedTail(bare, next: index + 1 < lines.count ? lines[index + 1] : "") { break }
            if bare.hasPrefix(">") { continue }
            kept.append(line)
        }
        let result = kept.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        // Un message fait de la seule reprise : mieux vaut le montrer que laisser une bulle vide.
        return result.isEmpty ? text.trimmingCharacters(in: .whitespacesAndNewlines) : result
    }

    private static func startsQuotedTail(_ line: String, next: String) -> Bool {
        let lower = line.lowercased()
        if lower.hasPrefix("-----original message") || lower.hasPrefix("-----message d'origine") || lower.hasPrefix("---------- forwarded") {
            return true
        }
        let endings = ["a écrit :", "a écrit:", "wrote:", "escribió:", "ha scritto:"]
        let starts = ["le ", "on ", "el ", "il "]
        // La formule est parfois coupée sur deux lignes.
        let joined = lower + " " + next.trimmingCharacters(in: .whitespaces).lowercased()
        guard starts.contains(where: lower.hasPrefix) else { return false }
        if endings.contains(where: lower.hasSuffix) { return true }
        return lower.contains(where: \.isNumber) && endings.contains(where: joined.hasSuffix)
    }
}
