import Foundation

/// Publicités et lettres d'information : en-têtes de diffusion, puis les corrections de l'utilisateur (Bayes naïf local).
public enum BulkClassifier {
    /// Messages de diffusion qui n'ont rien d'une publicité : factures, commandes, codes…
    private static let transactional = [
        "facture", "commande", "reçu", "confirmation", "code de", "code :", "mot de passe", "connexion", "expédi", "livraison",
        "rendez-vous", "réservation", "billet", "invoice", "receipt", "order", "verification code", "sign-in", "shipped",
        "fattura", "ordine", "pedido", "factura", "recibo",
    ]

    public static func tokens(subject: String, fromEmail: String?) -> Set<String> {
        var result = Set(
            subject.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "%" })
                .map(String.init).filter { $0.count >= 3 || $0 == "%" }.prefix(30))
        if let domain = fromEmail.flatMap(MailDomain.ofAddress) { result.insert("@" + MailDomain.registrable(domain)) }
        if subject.contains("%") { result.insert("%") }
        return result
    }

    /// Compteurs appris : combien de fois un mot a été vu dans une publicité et dans un autre message.
    public struct Model: Sendable, Equatable {
        public var ads = 0
        public var others = 0
        public var words: [String: (ads: Int, others: Int)] = [:]
        public init() {}
        public static func == (a: Model, b: Model) -> Bool {
            a.ads == b.ads && a.others == b.others && a.words.keys == b.words.keys
        }

        /// Probabilité d'être une publicité ; `nil` tant qu'il n'y a pas assez de corrections des deux sortes.
        public func probability(_ tokens: Set<String>) -> Double? {
            guard ads >= 5, others >= 5 else { return nil }
            var logOdds = 0.0
            var known = 0
            for token in tokens {
                guard let seen = words[token] else { continue }
                known += 1
                let inAds = Double(seen.ads + 1) / Double(ads + 2)
                let inOthers = Double(seen.others + 1) / Double(others + 2)
                logOdds += log(inAds / inOthers)
            }
            return known < 2 ? nil : 1 / (1 + exp(-logOdds))
        }
    }

    public static func isAd(bulk: Bool, subject: String, fromEmail: String?, model: Model?) -> Bool {
        let probability = model?.probability(tokens(subject: subject, fromEmail: fromEmail))
        if !bulk { return (probability ?? 0) > 0.97 }
        if let probability, probability < 0.1 { return false }
        let lower = subject.lowercased()
        if (probability ?? 0) < 0.9, transactional.contains(where: { lower.contains($0) }) { return false }
        return true
    }
}
