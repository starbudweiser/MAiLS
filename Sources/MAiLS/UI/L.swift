import Foundation

/// Texte localisé (fr, en, es, it ; anglais si la langue du système n'en fait pas partie). Aucun texte visible n'est écrit en dur dans les vues.
/// Si le premier nombre vaut 1 et que `clé.one` existe, c'est elle qui sert (« 1 message », pas « 1 messages »).
func L(_ key: String, _ args: CVarArg...) -> String {
    var format = NSLocalizedString(key, bundle: .main, comment: "")
    // Le nombre peut arriver déjà mis en forme, donc en texte.
    let number = args.first { argument in
        if argument is Int { return true }
        guard let text = argument as? String, text.first?.isNumber == true else { return false }
        return text.allSatisfy { $0.isNumber || $0.isWhitespace || $0 == "," || $0 == "." }
    }
    if let number, "\(number)" == "1" {
        let singular = NSLocalizedString(key + ".one", bundle: .main, comment: "")
        if singular != key + ".one" { format = singular }
    }
    return args.isEmpty ? format : String(format: format, locale: Locale.current, arguments: args)
}
