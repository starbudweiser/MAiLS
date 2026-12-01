import AppKit

/// Apparence choisie dans les réglages : sombre par défaut, clair sable, ou celle du Mac.
enum Appearance: String, CaseIterable {
    case light, dark, system

    private static let key = "appearance"

    static var saved: Appearance {
        UserDefaults.standard.string(forKey: key).flatMap(Appearance.init) ?? .dark
    }

    @MainActor func apply() {
        UserDefaults.standard.set(rawValue, forKey: Self.key)
        switch self {
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .system: NSApp.appearance = nil
        }
    }

    var label: String { L("appearance.\(rawValue)") }
}
