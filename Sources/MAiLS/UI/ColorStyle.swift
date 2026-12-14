import AppKit
import Observation
import SwiftUI

/// Les trois jeux de couleurs au choix (maquette `maquettes/couleurs.html`).
enum ColorStyle: String, CaseIterable {
    /// A : fond pâle et dessin de la même teinte.
    case soft
    /// B : pastilles pleines mais claires, dessin sombre.
    case matte
    /// C : presque tout en gris.
    case neutral

    var label: String { L("colors.style.\(rawValue)") }

    /// Fond et dessin d'une pastille de la couleur donnée.
    func tile(_ color: Color) -> (fill: Color, ink: Color) {
        let hue = Hue.nearest(to: color)
        switch self {
        case .soft: return (hue.trait.opacity(0.15), hue.trait)
        case .matte: return (Color(nsColor: Theme.hex(hue.pastel)), Color(nsColor: Theme.hex(0x1C1C1F)))
        case .neutral: return (Theme.floatingControl, Theme.text)
        }
    }

    /// Bouton principal.
    var primary: (fill: Color, ink: Color) {
        if self == .matte { return (Color(nsColor: Theme.hex(Hue.blue.pastel)), Color(nsColor: Theme.hex(0x14233A))) }
        return (Hue.blue.trait.opacity(0.18), Hue.blue.trait)
    }

    /// Bouton qui détruit ou bloque : même traitement que le bouton principal, en rouge.
    var destructive: (fill: Color, ink: Color) {
        let red = Hue.all[4]
        if self == .matte { return (Color(nsColor: Theme.hex(red.pastel)), Color(nsColor: Theme.hex(0x3A1614))) }
        return (red.trait.opacity(0.18), red.trait)
    }

    /// Interrupteurs allumés : vert pastel, jamais le vert vif du système.
    static let switchTint = Color(nsColor: Theme.hex(Hue.all[5].pastel))
}

private struct Hue {
    /// Couleur vive d'origine, pastel (fond sombre), foncée (fond sable).
    let vivid: Int
    let pastel: Int
    let deep: Int

    static let blue = Hue(vivid: 0x0A84FF, pastel: 0x9CC3F0, deep: 0x2F5F8F)
    static let all = [
        blue,
        Hue(vivid: 0x30B0C7, pastel: 0x9FD3DC, deep: 0x2C6B75),
        Hue(vivid: 0xFF9F0A, pastel: 0xE8C996, deep: 0x8A6220),
        Hue(vivid: 0x5E5CE6, pastel: 0xBCB9EC, deep: 0x4B4794),
        Hue(vivid: 0xFF453A, pastel: 0xEEB0AD, deep: 0x97433F),
        Hue(vivid: 0x248A3D, pastel: 0xACD6B4, deep: 0x356B43),
        Hue(vivid: 0xBF5AF2, pastel: 0xD6B6E8, deep: 0x6E428A),
        Hue(vivid: 0xFF6B2B, pastel: 0xEFBFA2, deep: 0x95491F),
        Hue(vivid: 0x8A8A92, pastel: 0xC3C3CA, deep: 0x55524B),
    ]

    static func nearest(to color: Color) -> Hue {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return blue }
        func distance(_ hue: Hue) -> CGFloat {
            let v = Theme.hex(hue.vivid)
            return pow(v.redComponent - c.redComponent, 2) + pow(v.greenComponent - c.greenComponent, 2) + pow(v.blueComponent - c.blueComponent, 2)
        }
        return all.min { distance($0) < distance($1) } ?? blue
    }

    /// Trait lisible sur les deux thèmes.
    var trait: Color {
        let pastel = pastel, deep = deep
        return Color(nsColor: NSColor(name: nil) { appearance in
            Theme.hex(appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? pastel : deep)
        })
    }
}

/// Couleur du message choisi dans la liste (maquette `maquettes/selection_pastel.html`) : pastel plein, texte sombre.
enum SelectionTint: String, CaseIterable {
    case sky, lagoon, mint, lavender, lilac, rose, peach, apricot, pearl

    private var codes: (dark: Int, light: Int, ink: Int) {
        switch self {
        case .sky: (0x9CC3F0, 0xB9D3F0, 0x14233A)
        case .lagoon: (0x9FD3DC, 0xB3DDE3, 0x12302F)
        case .mint: (0xACD6B4, 0xBFE0C5, 0x15301B)
        case .lavender: (0xBCB9EC, 0xCFCDF0, 0x201E42)
        case .lilac: (0xD6B6E8, 0xE2CBEF, 0x2E1A3A)
        case .rose: (0xEEB0AD, 0xF1C6C4, 0x3A1614)
        case .peach: (0xEFBFA2, 0xF2CFB9, 0x3A1C0C)
        case .apricot: (0xE8C996, 0xEED7AF, 0x33240C)
        case .pearl: (0xC3C3CA, 0xD3CFC3, 0x1C1C1F)
        }
    }

    /// Fond de la ligne : un peu plus clair sur le thème sable.
    var fill: NSColor {
        let c = codes
        return NSColor(name: nil) { a in Theme.hex(a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? c.dark : c.light) }
    }
    var ink: NSColor { Theme.hex(codes.ink) }
    /// Pastel plein, le même sur les deux thèmes (petits pictogrammes).
    var pastel: NSColor { Theme.hex(codes.dark) }
    var label: String { L("colors.selection.\(rawValue)") }

    /// Voile léger sur la colonne de gauche : une teinte, pas un aplat (interfaces reposantes).
    /// Ligne choisie sur une colonne teintée : la même teinte, plus soutenue (le gris neutre jurerait).
    var chosenRow: Color {
        let c = codes
        return Color(nsColor: NSColor(name: nil) { a in
            a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? Theme.hex(c.dark).withAlphaComponent(0.34) : Theme.hex(c.dark).withAlphaComponent(0.62)
        })
    }

    /// `level` de 0 à 1 (réglage « Intensité ») ; 0,5 donne 21 % en sombre et 58 % en sable.
    func wash(level: Double) -> Color {
        let c = codes
        let dark = 0.05 + level * 0.32, light = 0.18 + level * 0.8
        return Color(nsColor: NSColor(name: nil) { a in
            a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? Theme.hex(c.dark).withAlphaComponent(dark) : Theme.hex(c.light).withAlphaComponent(min(1, light))
        })
    }
}

/// Ligne d'un message étiqueté (maquette `maquettes/lignes_etiquettes.html`) : quatre rendus, ou aucun.
enum LabelRowStyle: String, CaseIterable {
    case none, veil, edge, strong, full

    var label: String { L("colors.labelRows.\(rawValue)") }

    /// Part de la couleur dans le fond de la ligne, en sombre et sur le sable.
    var strength: (dark: CGFloat, light: CGFloat) {
        switch self {
        case .veil: (0.17, 0.42)
        case .edge: (0.10, 0.24)
        case .strong: (0.28, 0.70)
        case .none, .full: (0, 0)
        }
    }
}

/// Couleurs d'une ligne étiquetée qui garde son texte clair (ou sombre sur le sable).
enum LabelRowColors {
    private static func dynamic(_ dark: @escaping () -> NSColor, _ light: @escaping () -> NSColor) -> NSColor {
        NSColor(name: nil) { a in a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark() : light() }
    }

    /// Fond opaque : la carte mêlée au pastel.
    static func fill(_ tint: SelectionTint, style: LabelRowStyle) -> NSColor {
        let strength = style.strength
        func mix(_ card: Int, _ fraction: CGFloat) -> NSColor {
            Theme.hex(card).blended(withFraction: fraction, of: tint.pastel) ?? Theme.hex(card)
        }
        return dynamic({ mix(0x1C1C1F, strength.dark) }, { mix(0xF7F1E3, strength.light) })
    }

    /// Barre de gauche du style « liseré », un peu plus soutenue sur le sable.
    static func edge(_ tint: SelectionTint) -> NSColor {
        dynamic({ tint.pastel }, { tint.pastel.blended(withFraction: 0.35, of: tint.ink) ?? tint.pastel })
    }

    /// Texte discret (message lu, date, début du texte) : éclairci pour rester lisible sur la teinte.
    static let quiet = dynamic({ Theme.hex(0xD1D1D6) }, { Theme.hex(0x3D3626) })
    /// Fond des pastilles et de l'avatar sur une ligne teintée.
    static let chip = dynamic({ NSColor.black.withAlphaComponent(0.24) }, { NSColor.white.withAlphaComponent(0.55) })

    static func chipInk(_ tint: SelectionTint) -> NSColor {
        dynamic({ tint.pastel.blended(withFraction: 0.2, of: .white) ?? tint.pastel }, { tint.ink })
    }
}

enum ColorZone: String, CaseIterable {
    case sidebar, list, interface
}

/// Le choix de l'utilisateur : un style pour toute l'interface, ou un par zone.
@MainActor
@Observable
final class ColorPrefs {
    static let shared = ColorPrefs()

    var perZone = UserDefaults.standard.bool(forKey: "colors.perZone") {
        didSet { UserDefaults.standard.set(perZone, forKey: "colors.perZone") }
    }
    private var styles: [ColorZone: ColorStyle] = Dictionary(uniqueKeysWithValues: ColorZone.allCases.map { zone in
        (zone, UserDefaults.standard.string(forKey: "colors.\(zone.rawValue)").flatMap(ColorStyle.init) ?? .soft)
    })

    /// Hors réglage par zone, le choix « interface » vaut partout.
    func style(_ zone: ColorZone) -> ColorStyle { styles[perZone ? zone : .interface] ?? .soft }

    func choice(_ zone: ColorZone) -> ColorStyle { styles[zone] ?? .soft }

    func set(_ style: ColorStyle, for zone: ColorZone) {
        styles[zone] = style
        UserDefaults.standard.set(style.rawValue, forKey: "colors.\(zone.rawValue)")
    }

    /// Message choisi : pêche par défaut.
    var selection = UserDefaults.standard.string(forKey: "colors.selection").flatMap(SelectionTint.init) ?? .peach {
        didSet { UserDefaults.standard.set(selection.rawValue, forKey: "colors.selection") }
    }

    /// Ligne d'un message étiqueté : voile par défaut.
    var labelRows = UserDefaults.standard.string(forKey: "colors.labelRows").flatMap(LabelRowStyle.init) ?? .veil {
        didSet { UserDefaults.standard.set(labelRows.rawValue, forKey: "colors.labelRows") }
    }

    /// Ligne étiquetée choisie : à la couleur de l'étiquette, sinon à la couleur de sélection habituelle.
    var labelSelection = UserDefaults.standard.object(forKey: "colors.labelRows.selection") as? Bool ?? true {
        didSet { UserDefaults.standard.set(labelSelection, forKey: "colors.labelRows.selection") }
    }

    /// Nom de l'étiquette sur la ligne colorée (l'échéance reste dans les deux cas).
    var labelName = UserDefaults.standard.object(forKey: "colors.labelRows.name") as? Bool ?? true {
        didSet { UserDefaults.standard.set(labelName, forKey: "colors.labelRows.name") }
    }

    /// Teinte de fond de la colonne de gauche ; aucune par défaut.
    var sidebarTint = UserDefaults.standard.string(forKey: "colors.sidebarTint").flatMap(SelectionTint.init) {
        didSet { UserDefaults.standard.set(sidebarTint?.rawValue, forKey: "colors.sidebarTint") }
    }

    /// Intensité de cette teinte, de 0 (à peine) à 1 (marquée).
    var sidebarTintLevel = UserDefaults.standard.object(forKey: "colors.sidebarTintLevel") as? Double ?? 0.5 {
        didSet { UserDefaults.standard.set(sidebarTintLevel, forKey: "colors.sidebarTintLevel") }
    }

    /// Fond des messages affichés : crème par défaut ; l'impression et le PDF restent blancs.
    var paper = UserDefaults.standard.string(forKey: "colors.paper").flatMap(PaperChoice.init) ?? .cream {
        didSet { UserDefaults.standard.set(paper.rawValue, forKey: "colors.paper") }
    }

    /// Fond de la ligne choisie dans la colonne de gauche.
    var sidebarSelected: Color { sidebarTint?.chosenRow ?? Theme.selected }

    /// Change à chaque réglage : la liste (AppKit) se redessine.
    var signature: String { (ColorZone.allCases.map { style($0).rawValue } + [selection.rawValue, labelRows.rawValue, "\(labelSelection)", "\(labelName)"]).joined(separator: "-") }
}

/// Fond des messages à l'écran : blanc d'origine, crème ou beige.
enum PaperChoice: String, CaseIterable {
    case white, cream, beige

    /// Couleur posée à la place des fonds blancs, ou rien pour garder le blanc.
    var hex: String? {
        switch self {
        case .white: nil
        case .cream: Theme.paperCream
        case .beige: Theme.paperBeige
        }
    }
}

extension EnvironmentValues {
    @Entry var colorZone: ColorZone = .interface
}

/// Réglages › Couleurs.
struct ColorSettingsRows: View {
    @State private var prefs = ColorPrefs.shared

    var body: some View {
        VStack(spacing: 0) {
            line(L("colors.scope")) {
                Segmented(options: [false, true], selection: prefs.perZone,
                          label: { $0 ? L("colors.scope.zones") : L("colors.scope.all") }, onSelect: { prefs.perZone = $0 })
            }
            if prefs.perZone {
                ForEach(ColorZone.allCases, id: \.self) { zone in
                    separator
                    line(L("colors.zone.\(zone.rawValue)")) { picker(zone) }
                }
            } else {
                separator
                line(L("colors.style")) { picker(.interface) }
            }
            separator
            line(L("colors.selection")) { selectionPicker }
            separator
            line(L("colors.labelRows")) {
                Segmented(options: LabelRowStyle.allCases, selection: prefs.labelRows, label: { $0.label }, onSelect: { prefs.labelRows = $0 })
            }
            if prefs.labelRows != .none {
                separator
                line(L("colors.labelRows.selection")) {
                    Segmented(options: [true, false], selection: prefs.labelSelection,
                              label: { $0 ? L("colors.labelRows.selection.label") : L("colors.labelRows.selection.usual") },
                              onSelect: { prefs.labelSelection = $0 })
                }
                separator
                line(L("colors.labelRows.name")) {
                    Toggle(L("colors.labelRows.name"), isOn: $prefs.labelName)
                        .labelsHidden().toggleStyle(.switch).tint(ColorStyle.switchTint)
                }
            }
            separator
            line(L("colors.sidebarTint")) { sidebarPicker }
            if prefs.sidebarTint != nil {
                separator
                line(L("colors.sidebarTint.level")) {
                    HStack(spacing: 10) {
                        Slider(value: $prefs.sidebarTintLevel, in: 0...1).frame(width: 180).tint(ColorStyle.switchTint)
                        Text("\(Int((prefs.sidebarTintLevel * 100).rounded())) %").font(Theme.font(12)).foregroundStyle(Theme.textMuted)
                            .monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                }
            }
        }
    }

    private var sidebarPicker: some View {
        HStack(spacing: 6) {
            let none = prefs.sidebarTint == nil
            Button { prefs.sidebarTint = nil } label: {
                Image(systemName: "circle.slash").font(.system(size: 14)).foregroundStyle(Theme.textMuted)
                    .frame(width: 18, height: 18).padding(3)
                    .overlay(Circle().strokeBorder(none ? Theme.accent : .clear, lineWidth: 2))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(L("colors.sidebarTint.none")).accessibilityLabel(L("colors.sidebarTint.none"))
            .accessibilityAddTraits(none ? .isSelected : [])
            ForEach(SelectionTint.allCases, id: \.self) { tint in
                let on = prefs.sidebarTint == tint
                Button { prefs.sidebarTint = tint } label: {
                    Circle().fill(Color(nsColor: tint.fill))
                        .frame(width: 18, height: 18)
                        .padding(3)
                        .overlay(Circle().strokeBorder(on ? Theme.accent : .clear, lineWidth: 2))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(tint.label)
                .accessibilityLabel(tint.label)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private var selectionPicker: some View {
        HStack(spacing: 6) {
            ForEach(SelectionTint.allCases, id: \.self) { tint in
                let on = prefs.selection == tint
                Button { prefs.selection = tint } label: {
                    Circle().fill(Color(nsColor: tint.fill))
                        .frame(width: 18, height: 18)
                        .padding(3)
                        .overlay(Circle().strokeBorder(on ? Theme.accent : .clear, lineWidth: 2))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(tint.label)
                .accessibilityLabel(tint.label)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private var separator: some View { Rectangle().fill(Theme.separator).frame(height: 0.5) }

    private func picker(_ zone: ColorZone) -> some View {
        HStack(spacing: 10) {
            // Aperçu de trois pastilles dans le style choisi.
            ForEach([Theme.blue, Theme.orange, Theme.red], id: \.self) { color in
                let look = prefs.choice(zone).tile(color)
                RoundedRectangle(cornerRadius: Theme.R.tile).fill(look.fill)
                    .overlay(Circle().fill(look.ink).frame(width: 6, height: 6))
                    .frame(width: 18, height: 18)
                    .accessibilityHidden(true)
            }
            Segmented(options: ColorStyle.allCases, selection: prefs.choice(zone), label: { $0.label },
                      onSelect: { prefs.set($0, for: zone) })
        }
    }

    private func line<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            Text(title)
            Spacer(minLength: 12)
            content()
        }
        .padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 46)
    }
}
