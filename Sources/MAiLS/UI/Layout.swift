import SwiftUI

/// Disposition de la fenêtre (maquette `maquettes/affichage_vertical.html`, A « Liste au-dessus », validée le 07/12/2026).
enum LayoutChoice: String, CaseIterable {
    case auto, classic, vertical

    var label: String { L("layout.\(rawValue)") }
}

@MainActor
@Observable
final class LayoutPrefs {
    static let shared = LayoutPrefs()

    var choice = UserDefaults.standard.string(forKey: "layout").flatMap(LayoutChoice.init) ?? .auto {
        didSet { UserDefaults.standard.set(choice.rawValue, forKey: "layout") }
    }
    /// Fenêtre en plein écran : macOS masque les boutons de fenêtre, leur place n'est plus réservée.
    var fullScreen = false
    /// Place laissée aux boutons de fenêtre devant un titre (0 en plein écran).
    func lightsRoom(_ width: CGFloat) -> CGFloat { fullScreen ? 0 : width }
    /// Taille de la fenêtre, tenue par `RootView`.
    var window = CGSize(width: 1200, height: 800)

    /// Liste au-dessus du lecteur : réglage « Verticale », ou « Auto » dans une fenêtre plus haute que large.
    var vertical: Bool {
        switch choice {
        case .vertical: true
        case .classic: false
        case .auto: window.height > window.width
        }
    }

    /// ⌥⌘O : passe à l'autre disposition (le choix devient explicite).
    func toggle() { choice = vertical ? .classic : .vertical }

    // MARK: Mesures de la disposition verticale

    /// Part de la hauteur de la carte prise par la liste au départ (réglable à la poignée, retenue).
    static let listShareDefault = 0.38
    static let listMinHeight: CGFloat = 140
    static let readerMinHeight: CGFloat = 220
    /// Pendant l'écriture : la liste repliée en une ligne, le lecteur sur 32 % de la carte, le panneau dessous.
    static let foldedListHeight: CGFloat = 40
    static func writingReaderHeight(card: CGFloat) -> CGFloat { (card * 0.32).rounded() }
    /// Texte du lecteur centré sur cette largeur au plus.
    static let readerColumn: CGFloat = 720
    /// Sous cette largeur, la barre d'outils se resserre.
    static let compactToolbar: CGFloat = 1000
}

private struct CenteredReaderKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// Le lecteur est pleine largeur (disposition verticale) : son texte se centre sur 720 px.
    var centeredReader: Bool {
        get { self[CenteredReaderKey.self] }
        set { self[CenteredReaderKey.self] = newValue }
    }
}
