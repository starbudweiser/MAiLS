import AppKit
import MAiLSCore
import SwiftUI

// Pièces communes des trois modes, aux mesures de la maquette `maquettes/modes.html`.

struct ModeButtonStyle: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let look = ColorPrefs.shared.style(.interface).primary
        configuration.label
            .labelStyle(ScaledIconLabelStyle(base: 12.5))
            .font(Theme.font(12.5, .semibold))
            .foregroundStyle(primary ? look.ink : Theme.text)
            .lineLimit(1)
            .padding(.horizontal, 13)
            .frame(height: 32)
            .rounded(primary ? look.fill : Theme.floatingControl, radius: Theme.R.row)
            .opacity(enabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .contentShape(Rectangle())
    }
}

/// Bouton avec son pictogramme et, s'il en a une, sa touche.
struct ModeButton: View {
    let title: String
    var symbol: String?
    var key: String?
    var primary = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
                Text(title)
                if let key { KeyCap(key).accessibilityHidden(true) }
            }
        }
        .buttonStyle(ModeButtonStyle(primary: primary))
        .fixedSize()
    }
}

struct KeyCap: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(Theme.font(10.5, .semibold))
            .padding(.horizontal, 4)
            .frame(minHeight: 15)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(lineWidth: 1))
            .opacity(0.65)
    }
}

/// Rond aux initiales, de la couleur habituelle du correspondant.
struct Avatar: View {
    let name: String
    let email: String
    var size: CGFloat = 34

    var body: some View {
        let color = Theme.palette[Identicon.colorIndex(for: email.isEmpty ? name : email, count: Theme.palette.count)]
        let look = ColorPrefs.shared.style(.interface).tile(color)
        Text(Identicon.initials(name))
            .font(Theme.font(size * 0.34, .bold))
            .foregroundStyle(look.ink)
            .frame(width: size, height: size)
            .background(Circle().fill(look.fill))
            .accessibilityHidden(true)
    }
}

struct ModeTag: View {
    let text: String
    var color = Theme.orange
    var symbol: String?

    var body: some View {
        let look = ColorStyle.soft.tile(color)
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
            Text(text)
        }
        .font(Theme.font(11, .semibold))
        .foregroundStyle(look.ink)
        .lineLimit(1)
        .padding(.horizontal, 8)
        .frame(height: 22)
        .rounded(look.fill, radius: Theme.R.button)
    }
}

/// Une pièce jointe en pastille : aperçu au clic, enregistrement au clic droit.
struct ModeFileChip: View {
    let name: String
    var detail: String?
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: AttachmentKind(filename: name).symbol).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).lineLimit(1).truncationMode(.middle)
                    if let detail { Text(detail).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted).lineLimit(1) }
                }
            }
            .font(Theme.font(12))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .rounded(Theme.sunken, radius: Theme.R.row)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Pièces jointes du message ouvert par le Flux ou le Tableau.
struct OpenedFiles: View {
    @Environment(AppModel.self) private var model
    let attachments: [AttachmentInfo]

    var body: some View {
        WrapLayout(spacing: 8) {
            ForEach(attachments, id: \.position) { item in
                ModeFileChip(name: item.filename) {
                    guard let ref = model.ref(item) else { return }
                    if AttachmentKind(filename: item.filename).canRunCode { model.save([ref]) } else { model.preview(ref) }
                }
                .contextMenu {
                    Button(L("att.save")) { if let ref = model.ref(item) { model.save([ref]) } }
                }
            }
        }
    }
}

/// « Liste | Flux | Personnes | Tableau », montré dès qu'un mode est activé.
struct ModeSwitcher: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(model.modes.choices.enumerated()), id: \.element) { index, mode in
                let on = model.modes.current == mode
                Button { model.setMode(mode) } label: {
                    Text(mode.title)
                        .font(Theme.font(12, on ? .semibold : .regular))
                        .foregroundStyle(on ? Theme.textStrong : Theme.textMuted)
                        .lineLimit(1)
                        .padding(.horizontal, 11)
                        .frame(height: 26)
                        .rounded(on ? Theme.control : .clear, radius: 10)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("⌘\(index + 1)")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .rounded(Theme.sunken, radius: Theme.R.capsule)
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("mode.switcher"))
    }
}

/// La fenêtre en mode : bandeau (nom, sélecteur, « ? », actions) puis l'écran du mode.
struct ModeRoot: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                // Place des boutons de fenêtre.
                Color.clear.frame(width: LayoutPrefs.shared.lightsRoom(70), height: 1)
                AppName()
                ModeSwitcher().padding(.leading, 8)
                Button { model.modes.explaining = model.modes.current } label: { Text(verbatim: "?") }
                    .buttonStyle(ModeButtonStyle())
                    .help(L("mode.help"))
                    .accessibilityLabel(L("mode.help"))
                Spacer(minLength: 8)
                switch model.modes.current {
                case .flux: FluxActions()
                case .people: PeopleActions()
                case .board: BoardActions()
                case .list: EmptyView()
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 52)
            .background(WindowDragArea())
            Group {
                switch model.modes.current {
                case .flux: FluxView()
                case .people: PeopleView()
                case .board: BoardView()
                case .list: EmptyView()
                }
            }
            .padding([.horizontal, .bottom], Theme.M.margin)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(Theme.text)
        .font(Theme.font(13))
    }
}

struct ModeToastView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let toast = model.modes.toast, model.inMode {
            HStack(spacing: 14) {
                Text(toast.text).font(Theme.font(13, .semibold)).foregroundStyle(Theme.textStrong).lineLimit(1)
                if toast.undo { ModeButton(title: L("mode.undo"), key: "Z") { model.fluxUndo() } }
            }
            .padding(.leading, 16).padding([.vertical, .trailing], 8)
            .frame(minHeight: 48)
            .surface(Theme.floating, radius: Theme.R.capsule)
            .shadow(color: .black.opacity(0.22), radius: 16, y: 10)
            .padding(.horizontal, 40)
            .padding(.bottom, 70)
        }
    }
}
