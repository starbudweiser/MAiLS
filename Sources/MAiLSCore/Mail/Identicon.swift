import Foundation

/// Repères visuels stables : initiales d'un expéditeur et couleur d'une clé (mêmes d'un lancement à l'autre).
public enum Identicon {
    /// Index dans une palette de `count` couleurs. Hachage FNV-1a : `hashValue` de Swift change à chaque lancement.
    public static func colorIndex(for key: String, count: Int) -> Int {
        guard count > 0 else { return 0 }
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in key.lowercased().utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return Int(hash % UInt64(count))
    }

    /// Une ou deux initiales : les deux premiers mots qui commencent par une lettre ou un chiffre.
    public static func initials(_ name: String) -> String {
        let words = name.split { !($0.isLetter || $0.isNumber) }
        let letters = words.prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }
}
