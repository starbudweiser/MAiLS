// Flat Round Design de Socle, arrondis « Doux » (8 px), tel que validé dans maquettes/detail.html le 01/12/2026.
// Seul endroit où les couleurs, rayons et tailles de texte de l'interface sont écrits.
import AppKit
import SwiftUI

enum Theme {
    // MARK: Couleurs (sombre / clair sable)

    static let bg = pair(0x131316, 0xECE3D0)            // fond de fenêtre
    static let card = pair(0x1C1C1F, 0xF7F1E3)          // carte de contenu
    static let panel = pair(0x232327, 0xF7F1E3)         // surface posée : panneau, capsules
    /// Fonds « papier » des messages affichés (sable de Socle) : crème = surface, beige = fond.
    static let paperCream = "#F7F1E3"
    static let paperBeige = "#ECE3D0"
    static let floating = pair(0x2C2C31, 0xF7F1E3)      // feuille, confirmation
    static let control = pair(0x2C2C31, 0xE1D6BD)       // remplissage de contrôle
    static let selected = pair(0x35353A, 0xDBCDAE)      // ligne choisie
    static let sunken = pair(0x0C0C0E, 0xE6DCC4)        // fond d'un choix segmenté
    static let field = pair(0x1C1C1F, 0xFFFAF0)         // carte de saisie sur une surface flottante
    static let quoteCard = pair(0x232327, 0xEFE7D4)     // message cité dans le panneau d'écriture
    static let quoteBar = pair(0x9CC3F0, 0x7FA6CF)      // filet pastel de la citation
    static let separator = pair(0x303035, 0xD6C9AB)
    static let textStrong = pair(0xFFFFFF, 0x1C180E)
    static let text = pair(0xF5F5F7, 0x2B2619)
    static let textMuted = pair(0x98989F, 0x5C533D)
    static let textSubtle = pair(0x8A8A92, 0x5F553E)
    static let accent = pair(0x0A84FF, 0x0369A1)
    static let success = pair(0x30D158, 0x276038)
    static let warning = pair(0xFF9F0A, 0x764B06)
    /// Chercher dans le texte : résultats en abricot pâle, le courant plus soutenu avec un texte sombre (maquette `redaction_outils.html`, 3).
    static let findHit = hex(0xE8C996, alpha: 0.4)
    static let findCurrent = hex(0xE8C996)
    static let findCurrentInk = hex(0x2B2619)
    static let danger = pair(0xFF453A, 0x9E2C1B)
    static let destructiveFill = pair(0xD70015, 0xD70015)
    static let scrim = Color(nsColor: NSColor(name: nil) { a in
        isDark(a) ? NSColor.black.withAlphaComponent(0.34) : hex(0x2B2619).withAlphaComponent(0.24)
    })
    /// Bouton secondaire sur une surface flottante : en sombre, `control` s'y confondrait.
    static let floatingControl = Color(nsColor: NSColor(name: nil) { a in
        isDark(a) ? NSColor.white.withAlphaComponent(0.10) : hex(0xE1D6BD)
    })

    /// Pastilles colorées (dossiers, avatars).
    static let palette: [Color] = [0xBF5AF2, 0x248A3D, 0x5E5CE6, 0x30B0C7, 0xFF9F0A, 0x0A84FF, 0xFF453A].map { Color(nsColor: hex($0)) }
    static let blue = Color(nsColor: hex(0x0A84FF))
    static let cyan = Color(nsColor: hex(0x30B0C7))
    static let orange = Color(nsColor: hex(0xFF9F0A))
    static let indigo = Color(nsColor: hex(0x5E5CE6))
    static let red = Color(nsColor: hex(0xFF453A))
    static let green = Color(nsColor: hex(0x248A3D))

    // MARK: Mesures

    enum R {
        static let panel: CGFloat = 8
        static let row: CGFloat = 8
        static let button: CGFloat = 6
        static let capsule: CGFloat = 12
        static let tile: CGFloat = 6
        static let sheet: CGFloat = 18
    }

    enum M {
        static let margin: CGFloat = 8
        static let panelWidth: CGFloat = 300
        static let toolbarHeight: CGFloat = 44
        static let cardTop: CGFloat = 60
        static let topRow: CGFloat = 46
        static let row: CGFloat = 36
        static let doubleRow: CGFloat = 44
        static let listMin: CGFloat = 300
        static let listDefault: CGFloat = 330
        static let listMax: CGFloat = 520
        static let readerMin: CGFloat = 360
    }

    // MARK: Textes (SF Pro, tailles Apple)

    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight) }

    // MARK: Interne

    static func hex(_ v: Int, alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: alpha)
    }

    private static func isDark(_ a: NSAppearance) -> Bool { a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }

    private static func pair(_ dark: Int, _ light: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { a in hex(isDark(a) ? dark : light) })
    }
}

extension Text {
    /// Texte où la lettre minuscule du nom de l'appli prend la couleur du logo (règle « Nom de l'appli »).
    init(branded string: String) {
        var out = AttributedString(string)
        for range in Brand.lowercaseRanges(in: string) {
            if let r = Range(range, in: string), let a = Range(r, in: out) { out[a].foregroundColor = Brand.logoColor }
        }
        self.init(out)
    }
}
