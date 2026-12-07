import MAiLSCore
import SwiftUI

/// Réglages › Étiquettes et sons (maquette `maquettes/priorites_sons.html`).
struct LabelSoundSettingsTab: View {
    @State private var prefs = SoundPrefs.shared
    @State private var names: [FlagLabel: String] = Dictionary(uniqueKeysWithValues: FlagLabel.allCases.map { ($0, LabelNames.name($0)) })

    var body: some View {
        // Une colonne : la page tient dans la fenêtre de réglages de 760 pt (maquette `reglages.html`).
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 7) {
                title(L("label.settings"))
                VStack(spacing: 0) {
                    ForEach(FlagLabel.allCases, id: \.self) { label in
                        HStack(spacing: 10) {
                            Tile(symbol: "flag.fill", color: LabelLook.color(label), meaningful: true)
                            TextField(L("label.default.\(label.rawValue)"), text: Binding(
                                get: { names[label] ?? "" },
                                set: { names[label] = $0; LabelNames.rename(label, to: $0) }))
                                .textFieldStyle(.plain)
                                .padding(.horizontal, 8).frame(height: 26)
                                .rounded(Theme.control, radius: Theme.R.button)
                            Text("⌥⌘\(label.rawValue)").font(Theme.font(11)).foregroundStyle(Theme.textMuted).monospacedDigit()
                        }
                        .padding(.horizontal, 14).padding(.vertical, 5)
                        if label != FlagLabel.allCases.last { separator }
                    }
                }
                .surface(Theme.card, radius: Theme.R.panel)
                Text(L("label.settings.hint")).font(Theme.font(11)).foregroundStyle(Theme.textMuted)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 8)
            }
            .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 7) {
                title(L("sound.title"))
                VStack(spacing: 0) {
                    row(L("sound.enable")) { toggle(L("sound.enable"), $prefs.enabled) }
                    separator
                    row(L("sound.family")) {
                        Segmented(options: SoundFamily.allCases, selection: prefs.family, label: { L("sound.family.\($0.rawValue)") },
                                  onSelect: { prefs.family = $0; Sounds.play(.label, force: true) })
                    }
                    separator
                    row(L("sound.volume"), hint: L("sound.volume.hint")) {
                        Slider(value: $prefs.volume, in: 0.1...1) { editing in if !editing { Sounds.play(.receive, force: true) } }
                            .frame(width: 140).tint(ColorStyle.switchTint)
                    }
                    ForEach(UISound.Group.allCases, id: \.self) { group in
                        separator
                        row(L("sound.group.\(group.rawValue)"), hint: group == .receive ? L("sound.group.receive.hint") : nil) {
                            Button { Sounds.play(Self.sample(group), force: true) } label: {
                                Image(systemName: "play.fill").font(.system(size: 9))
                            }
                            .buttonStyle(FlatButtonStyle(compact: true)).help(L("sound.listen"))
                            toggle(L("sound.group.\(group.rawValue)"), Binding(get: { prefs.isOn(group) }, set: { prefs.set(group, $0) }))
                        }
                    }
                }
                .surface(Theme.card, radius: Theme.R.panel)
                .disabled(false)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.top, 8)
    }

    private static func sample(_ group: UISound.Group) -> UISound {
        switch group {
        case .receive: .receive
        case .actions: .archive
        case .labels: .label
        case .errors: .error
        }
    }

    private var separator: some View { Rectangle().fill(Theme.separator).frame(height: 0.5) }

    private func title(_ text: String) -> some View {
        Text(text).font(Theme.font(12, .semibold)).foregroundStyle(Theme.textMuted).padding(.horizontal, 8)
    }

    private func toggle(_ label: String, _ value: Binding<Bool>) -> some View {
        Toggle(label, isOn: value).labelsHidden().toggleStyle(.switch).tint(ColorStyle.switchTint)
    }

    private func row<Content: View>(_ title: String, hint: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).fixedSize(horizontal: false, vertical: true)
                if let hint {
                    Text(hint).font(Theme.font(11)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            content()
        }
        .padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 46)
    }
}
