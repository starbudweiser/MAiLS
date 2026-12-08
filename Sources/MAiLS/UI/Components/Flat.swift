// Composants partagés du Flat Round : surfaces, tuiles, pilules, boutons, choix segmenté, champs.
import AppKit
import SwiftUI

extension View {
    /// Surface posée : forme arrondie remplie et filet de 0,5 px, aucune ombre.
    func surface(_ fill: Color, radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(shape.fill(fill)).overlay(shape.strokeBorder(Theme.separator, lineWidth: 0.5).allowsHitTesting(false))
    }

    /// Surface flottante (feuille, confirmation) : la seule à porter une ombre.
    func floatingSurface() -> some View {
        surface(Theme.floating, radius: Theme.R.sheet).shadow(color: .black.opacity(0.22), radius: 16, y: 12)
    }

    func rounded(_ fill: Color, radius: CGFloat) -> some View {
        background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(fill))
    }
}

/// Pastille portant un pictogramme, dans le jeu de couleurs de sa zone.
struct Tile: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 24
    /// La couleur porte un sens (étiquette) : elle reste, en pastel, même dans le jeu sobre.
    var meaningful = false
    /// Plafond une fois agrandie (barre du haut : la pastille garde une marge dans sa capsule).
    var maxSize: CGFloat = .infinity
    @Environment(\.colorZone) private var zone

    var body: some View {
        let style = ColorPrefs.shared.style(zone)
        let look = (meaningful && style == .neutral ? ColorStyle.soft : style).tile(color)
        let size = min(size * IconPrefs.shared.size.scale, maxSize)
        // Le dessin tient dans une boîte de 56 % : les pictogrammes larges (paraphe, bac) gardent une marge.
        Image(systemName: symbol)
            .resizable().scaledToFit()
            .fontWeight(.medium)
            .foregroundStyle(look.ink)
            .frame(width: size * 0.56, height: size * 0.56)
            .frame(width: size, height: size)
            .rounded(look.fill, radius: Theme.R.tile)
            .accessibilityHidden(true)
    }
}

/// État en pilule teintée : toujours des mots, jamais la couleur seule.
struct Pill: View {
    let text: String
    let color: Color
    var dot = false
    @Environment(\.colorZone) private var zone

    var body: some View {
        let style = ColorPrefs.shared.style(zone)
        let soft = ColorStyle.soft.tile(color)
        let ink = style == .neutral ? Theme.text : soft.ink
        HStack(spacing: 6) {
            if dot { Circle().fill(soft.ink).frame(width: 7, height: 7).accessibilityHidden(true) }
            Text(text).font(Theme.font(11, .semibold)).foregroundStyle(ink).lineLimit(1)
        }
        .padding(.horizontal, 10)
        .frame(height: 24)
        .rounded(style == .neutral ? Theme.floatingControl : soft.fill, radius: Theme.R.button)
    }
}

struct FlatButtonStyle: ButtonStyle {
    enum Kind { case secondary, primary, destructive }
    var kind: Kind = .secondary
    /// Bouton de 30 px au texte de 12 : bandeaux du lecteur.
    var compact = false
    /// Pictogramme seul, bouton carré : le nom passe en bulle d'aide (`.help`).
    var iconOnly = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorZone) private var zone

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(ScaledIconLabelStyle(base: compact ? 12 : 13, iconOnly: iconOnly))
            .font(Theme.font(compact ? 12 : 13, .medium))
            .foregroundStyle(kind == .secondary ? Theme.text : kind == .primary ? ColorPrefs.shared.style(zone).primary.ink : ColorPrefs.shared.style(zone).destructive.ink)
            .lineLimit(1)
            .padding(.horizontal, iconOnly ? 0 : compact ? 11 : 16)
            .frame(minWidth: iconOnly ? (compact ? 30 : 34) : nil)
            .frame(height: compact ? 30 : 34)
            .rounded(fill, radius: Theme.R.button)
            .opacity(enabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .contentShape(Rectangle())
    }

    private var fill: Color {
        switch kind {
        case .secondary: Theme.floatingControl
        case .primary: ColorPrefs.shared.style(zone).primary.fill
        case .destructive: ColorPrefs.shared.style(zone).destructive.fill
        }
    }
}

/// Bouton carré posé (barre d'outils) ou discret (dans le panneau).
struct IconButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 36
    var radius: CGFloat = Theme.R.capsule
    var fill: Color? = Theme.panel
    var stroked = true
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(Theme.font(13 * IconPrefs.shared.size.scale))
                .foregroundStyle(fill == nil ? Theme.textMuted : Theme.text)
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(fill ?? (hovering ? Theme.control : .clear)))
                .overlay {
                    if stroked, fill != nil {
                        RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

struct Segmented<Value: Hashable>: View {
    let options: [Value]
    let selection: Value
    let label: (Value) -> String
    var fill = false
    let onSelect: (Value) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                let on = option == selection
                Button { onSelect(option) } label: {
                    Text(label(option))
                        .font(Theme.font(12))
                        .foregroundStyle(on ? Theme.text : Theme.textMuted)
                        .padding(.horizontal, fill ? 2 : 12)
                        .frame(maxWidth: fill ? .infinity : nil)
                        .frame(height: 26)
                        .rounded(on ? Theme.control : .clear, radius: Theme.R.capsule)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .rounded(Theme.sunken, radius: Theme.R.capsule)
        .fixedSize(horizontal: !fill, vertical: true)
    }
}

/// Champ de saisie en capsule, avec filet d'accent quand il a le clavier.
struct CapsuleField: ViewModifier {
    var height: CGFloat = 36
    var fill: Color = Theme.control
    var focused: Bool

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(Theme.font(13))
            .foregroundStyle(Theme.textStrong)
            .padding(.horizontal, 12)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: Theme.R.capsule, style: .continuous).fill(fill))
            .overlay(RoundedRectangle(cornerRadius: Theme.R.capsule, style: .continuous)
                .strokeBorder(focused ? Theme.accent : .clear, lineWidth: 2).allowsHitTesting(false))
    }
}

/// Confirmation flottante, centrée sur la fenêtre (maquette écran 10).
struct ConfirmDialog: View {
    let title: String
    let message: String
    let confirm: String
    /// Sans bouton d'annulation : simple avis à fermer.
    let cancel: String?
    let onConfirm: () -> Void
    let onCancel: () -> Void
    var kind: FlatButtonStyle.Kind = .destructive

    var body: some View {
        ZStack {
            Theme.scrim.contentShape(Rectangle()).onTapGesture(perform: onCancel)
            VStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64).padding(.bottom, 6).accessibilityHidden(true)
                Text(title).font(Theme.font(16, .bold)).foregroundStyle(Theme.textStrong)
                Text(branded: message).font(Theme.font(12.5)).foregroundStyle(Theme.textMuted).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    if let cancel { Button(cancel, action: onCancel).buttonStyle(FlatButtonStyle()).keyboardShortcut(.cancelAction) }
                    Button(confirm, action: onConfirm).buttonStyle(FlatButtonStyle(kind: kind)).keyboardShortcut(.defaultAction)
                }
                .padding(.top, 12)
            }
            .padding(24)
            .frame(width: 320)
            .floatingSurface()
        }
        .accessibilityAddTraits(.isModal)
    }
}

/// Zones vides du haut de la fenêtre : elles la déplacent (double-clic : agrandir).
struct WindowDragArea: NSViewRepresentable {
    final class Handle: NSView {
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { window?.performZoom(nil) } else { window?.performDrag(with: event) }
        }
    }

    func makeNSView(context: Context) -> NSView { Handle() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// Nom d'un bouton à pictogramme, montré au survol au-dessus du bouton (les bulles `.help` ne sortent pas toujours).
struct HoverHint: ViewModifier {
    let text: String
    @State private var hovering = false
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                hovering = inside
                if inside {
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(350))
                        if hovering { withAnimation(.easeOut(duration: 0.12)) { shown = true } }
                    }
                } else {
                    shown = false
                }
            }
            .overlay(alignment: .top) {
                if shown {
                    Text(text)
                        .font(Theme.font(11, .medium)).foregroundStyle(Theme.text)
                        .lineLimit(1).fixedSize()
                        .padding(.horizontal, 8).frame(height: 22)
                        .background(RoundedRectangle(cornerRadius: Theme.R.button, style: .continuous).fill(Theme.floating))
                        .overlay(RoundedRectangle(cornerRadius: Theme.R.button, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
                        .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
                        .offset(y: -28)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                        .accessibilityHidden(true)
                }
            }
            .zIndex(shown ? 1 : 0)
    }
}

extension View {
    func hoverHint(_ text: String) -> some View { modifier(HoverHint(text: text)) }
}

/// Étiquette de survol seulement quand le bouton n'affiche que son pictogramme.
struct OptionalHint: ViewModifier {
    let text: String?
    func body(content: Content) -> some View {
        if let text { content.hoverHint(text) } else { content }
    }
}
