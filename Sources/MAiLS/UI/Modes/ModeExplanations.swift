import SwiftUI

/// La fiche d'un mode : à sa première ouverture, puis par « ? ».
struct ModeExplainer: View {
    @Environment(AppModel.self) private var model
    let mode: ViewMode

    private var rows: [(key: String, text: String)] {
        switch mode {
        case .flux:
            [("E", L("action.archive")), ("H", L("flux.help.snooze")), ("R", L("compose.reply")), ("⌫", L("flux.help.trash")),
             ("→", L("flux.help.skip")), ("Z", L("mode.undo")), ("esc", L("mode.back"))]
        case .people:
            [("↑↓", L("people.help.move")), ("⏎", L("people.help.send")), ("⌘O", L("people.help.open")), ("esc", L("mode.back"))]
        case .board:
            [("answer", L("board.help.answer")), ("read", L("board.help.read")), ("waiting", L("board.help.waiting")),
             ("done", L("board.help.done"))].map { (L("board.lane.\($0.0)"), $0.1) }
        case .list: []
        }
    }

    var body: some View {
        ZStack {
            Theme.scrim.contentShape(Rectangle()).onTapGesture { model.modes.explaining = nil }
            VStack(alignment: .leading, spacing: 0) {
                Text(L("mode.\(mode.rawValue).headline")).font(Theme.font(17, .bold)).foregroundStyle(Theme.textStrong)
                Text(branded: L("mode.\(mode.rawValue).about")).font(Theme.font(13.5)).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                    ForEach(rows, id: \.key) { row in
                        GridRow {
                            KeyCap(row.key).gridColumnAlignment(.center)
                            Text(row.text).font(Theme.font(13)).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(minHeight: 24)
                    }
                }
                .padding(.top, 10)
                HStack {
                    Spacer()
                    ModeButton(title: L("mode.understood"), primary: true) { model.modes.explaining = nil }
                }
                .padding(.top, 14)
            }
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 24).padding(.vertical, 22)
            .frame(width: 460)
            .floatingSurface()
        }
        .accessibilityAddTraits(.isModal)
    }
}

/// Le petit dessin de chaque mode (150 × 92).
private struct ModeSchema: View {
    let mode: ViewMode

    var body: some View {
        Canvas { context, _ in
            let blue = ColorPrefs.shared.style(.interface).primary.ink
            func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: Color = Theme.control) {
                context.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: min(4, h / 2)), with: .color(color))
            }
            switch mode {
            case .flux:
                r(10, 16, 22, 60); r(40, 10, 70, 60); r(48, 20, 40, 5, Theme.textMuted); r(48, 32, 52, 4, Theme.panel); r(48, 42, 52, 4, Theme.panel)
                r(40, 74, 22, 10, blue); r(65, 74, 22, 10); r(90, 74, 22, 10); r(118, 16, 22, 60)
            case .people:
                r(8, 8, 40, 76); r(14, 14, 28, 8, blue); r(14, 28, 28, 8, Theme.panel); r(14, 42, 28, 8, Theme.panel)
                r(56, 14, 56, 14); r(84, 34, 58, 14, blue); r(56, 54, 48, 14); r(56, 74, 86, 10)
            case .board:
                for (i, x) in [CGFloat(8), 43, 78, 113].enumerated() {
                    r(x, 8, 30, 6, Theme.textMuted); r(x, 20, 30, 20)
                    if i < 3 { r(x, 44, 30, 20) }
                    if i < 1 { r(x, 68, 30, 18, blue) }
                }
            case .list: break
            }
        }
        .frame(width: 150, height: 92)
        .rounded(Theme.sunken, radius: Theme.R.row)
        .accessibilityHidden(true)
    }
}

/// Réglages › Modes.
struct ModeSettingsTab: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            (Text(L("modes.intro.strong")).bold() + Text(verbatim: " ") + Text(L("modes.intro")).foregroundColor(Theme.textMuted))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4).padding(.top, 8)
            ForEach(ViewMode.optional) { mode in
                HStack(spacing: 16) {
                    ModeSchema(mode: mode)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(mode.title).font(Theme.font(14, .bold)).foregroundStyle(Theme.textStrong)
                        Text(L("mode.\(mode.rawValue).purpose")).font(Theme.font(12.5)).fixedSize(horizontal: false, vertical: true)
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(1...3, id: \.self) { step in
                                Text(verbatim: "\(step). " + L("mode.\(mode.rawValue).step\(step)")).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .font(Theme.font(12)).foregroundStyle(Theme.textMuted).padding(.top, 3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Toggle(L("modes.enable", mode.title), isOn: Binding(
                        get: { model.modes.enabled.contains(mode) }, set: { model.setModeEnabled(mode, $0) }))
                        .labelsHidden().toggleStyle(.switch).tint(ColorStyle.switchTint)
                }
                .padding(.horizontal, 16).padding(.vertical, 14)
                .surface(Theme.card, radius: Theme.R.capsule)
            }
            Text(L("modes.footnote")).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted)
                .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
        }
    }
}
