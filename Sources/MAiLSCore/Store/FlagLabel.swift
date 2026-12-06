import Foundation

/// Étiquette d'action (maquette `maquettes/priorites_sons.html`, B). Chacune est une couleur de drapeau d'Apple Mail :
/// `\Flagged` plus les mots-clés `$MailFlagBit0..2`, donc visible sur l'iPhone et dans Mail.
public enum FlagLabel: Int, CaseIterable, Sendable, Codable, Hashable {
    case reply = 1, pay, waiting, read, important, personal, someday

    /// Couleur d'Apple Mail : 0 rouge, 1 orange, 2 jaune, 3 vert, 4 bleu, 5 violet, 6 gris.
    public var appleColor: Int {
        switch self {
        case .reply: 4
        case .pay: 1
        case .waiting: 2
        case .read: 3
        case .important: 0
        case .personal: 5
        case .someday: 6
        }
    }

    public init?(appleColor: Int) {
        guard let label = Self.allCases.first(where: { $0.appleColor == appleColor }) else { return nil }
        self = label
    }

    /// Les bits de couleur de cette étiquette, drapeau compris.
    public var flags: MessageFlags {
        var flags: MessageFlags = .flagged
        if appleColor & 1 != 0 { flags.insert(.colorBit0) }
        if appleColor & 2 != 0 { flags.insert(.colorBit1) }
        if appleColor & 4 != 0 { flags.insert(.colorBit2) }
        return flags
    }

    /// Condition SQL sur `m.flags` (alias `m`).
    var sqlClause: String { "(m.flags & 4 != 0 AND (m.flags >> 5) & 7 = \(appleColor))" }
}

extension MessageFlags {
    public static let colorBit0 = MessageFlags(rawValue: 32)
    public static let colorBit1 = MessageFlags(rawValue: 64)
    public static let colorBit2 = MessageFlags(rawValue: 128)
    public static let labelBits: MessageFlags = [.flagged, .colorBit0, .colorBit1, .colorBit2]

    /// L'étiquette portée : un drapeau sans couleur est rouge, donc « Important ».
    public var label: FlagLabel? {
        guard contains(.flagged) else { return nil }
        return FlagLabel(appleColor: (rawValue >> 5) & 7)
    }

    public func with(label: FlagLabel?) -> MessageFlags {
        var flags = subtracting(.labelBits)
        if let label { flags.formUnion(label.flags) }
        return flags
    }
}

/// Propose une étiquette d'après le contenu ; jamais appliquée sans un clic.
public enum LabelSuggester {
    public static func suggest(subject: String, text: String) -> FlagLabel? {
        let head = String(text.prefix(1500)).lowercased()
        let subject = subject.lowercased()
        let both = subject + "\n" + head
        let pay = ["facture", "invoice", "fattura", "factura", "à régler", "a régler", "montant dû", "amount due", "payment due",
                   "échéance de paiement", "avis d'échéance", "pago pendiente", "da pagare"]
        // Le mot dans l'objet suffit ; dans le texte, il faut aussi un montant.
        let amount = head.range(of: #"\d[\d  .]*[.,]\d{2}\s?(€|eur|\$|usd|chf)|(€|\$)\s?\d"#, options: .regularExpression) != nil
        let settled = ["payée", "paid", "reçu de paiement", "pagada", "pagata"].contains { both.contains($0) }
        if !settled, pay.contains(where: { subject.contains($0) }) || (amount && pay.contains(where: { head.contains($0) })) {
            return .pay
        }
        let asks = ["peux-tu", "pourriez-vous", "pouvez-vous", "pourrais-tu", "merci de me", "can you", "could you", "would you",
                    "puedes", "podrías", "puoi", "potresti", "qu'en penses-tu", "what do you think"]
        let question = head.split(separator: "\n").prefix(25).contains { $0.contains("?") && !$0.hasPrefix(">") }
        if asks.contains(where: { both.contains($0) }) && (question || subject.contains("?")) { return .reply }
        return nil
    }
}
