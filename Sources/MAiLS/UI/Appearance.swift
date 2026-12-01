import SwiftUI

/// Apparence choisie dans les réglages : sombre par défaut, clair sable de Socle, ou celle du système.
enum Appearance: String, CaseIterable {
    case dark, light, system

    private static let key = "appearance"

    static var saved: Appearance {
        UserDefaults.standard.string(forKey: key).flatMap(Appearance.init) ?? .dark
    }

    @MainActor func apply() {
        UserDefaults.standard.set(rawValue, forKey: Self.key)
        switch self {
        case .dark: Socle.apply(.dark)
        case .light: Socle.apply(.light)
        case .system: Socle.apply(.system)
        }
    }

    var label: String { L("appearance.\(rawValue)") }
}
