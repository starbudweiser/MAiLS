import Observation
import SwiftUI

/// Taille des pastilles, des pictogrammes et des avatars (Réglages › Général). Le texte garde sa taille.
enum IconSize: Int, CaseIterable {
    case normal, large, extraLarge

    var label: String { L("icons.size.\(self)") }
    var scale: CGFloat { [1, 1.25, 1.5][rawValue] }
    /// Hauteur d'une ligne de la barre latérale.
    var row: CGFloat { [36, 42, 48][rawValue] }
    /// Diamètre d'un avatar de la liste.
    var avatar: CGFloat { [32, 38, 44][rawValue] }
}

@MainActor
@Observable
final class IconPrefs {
    static let shared = IconPrefs()

    var size = IconSize(rawValue: UserDefaults.standard.integer(forKey: "icons.size")) ?? .normal {
        didSet { UserDefaults.standard.set(size.rawValue, forKey: "icons.size") }
    }
}

/// Pictogramme d'un bouton à libellé, à la taille choisie.
struct ScaledIconLabelStyle: LabelStyle {
    let base: CGFloat
    var iconOnly = false

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.font(.system(size: base * IconPrefs.shared.size.scale, weight: .medium))
            if !iconOnly { configuration.title }
        }
    }
}
