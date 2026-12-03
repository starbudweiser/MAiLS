import Foundation

/// Filtrage de la palette ⌘K : chaque mot saisi doit se trouver dans le titre, sans tenir compte des accents ni de la casse.
public enum CommandSearch {
    public static func matches(_ title: String, query: String) -> Bool {
        let folded = fold(title)
        return fold(query).split(separator: " ").allSatisfy { folded.contains($0) }
    }

    /// Les titres qui commencent par la saisie passent devant.
    public static func rank(_ title: String, query: String) -> Int {
        let q = fold(query).trimmingCharacters(in: .whitespaces)
        return q.isEmpty || fold(title).hasPrefix(q) ? 0 : 1
    }

    private static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
}
