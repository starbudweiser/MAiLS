import AppKit
import MAiLSCore
import SwiftUI

/// Couleurs des étiquettes : celles des drapeaux d'Apple Mail, passées en pastel par `ColorPrefs` (maquette `maquettes/priorites_sons.html`).
enum LabelLook {
    /// Pastel de la ligne : la même famille que les couleurs de sélection.
    static func tint(_ label: FlagLabel) -> SelectionTint {
        switch label {
        case .reply: .sky
        case .pay: .peach
        case .waiting: .apricot
        case .read: .mint
        case .important: .rose
        case .personal: .lavender
        case .someday: .pearl
        }
    }

    static func vivid(_ label: FlagLabel) -> Int {
        switch label {
        case .reply: 0x0A84FF
        case .pay: 0xFF6B2B
        case .waiting: 0xFF9F0A
        case .read: 0x248A3D
        case .important: 0xFF453A
        case .personal: 0x5E5CE6
        case .someday: 0x8A8A92
        }
    }

    static func color(_ label: FlagLabel) -> Color { Color(nsColor: Theme.hex(vivid(label))) }

    /// « ven. », « demain »… ; `soon` : la veille ou plus tard, un petit point le signale.
    static func dueText(_ epoch: Int64, now: Date = Date(), calendar: Calendar = .current) -> (text: String, soon: Bool) {
        let date = Date(timeIntervalSince1970: TimeInterval(epoch))
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        let text: String
        if days < 0 { text = L("label.due.late") }
        else if days == 0 { text = L("label.due.today") }
        else if days == 1 { text = L("label.due.tomorrow") }
        else if days < 7 { text = date.formatted(.dateTime.weekday(.abbreviated)) }
        else { text = date.formatted(.dateTime.day().month(.abbreviated)) }
        return (text, days <= 1)
    }
}

/// Section « À traiter » de la barre latérale : Tout, puis chaque étiquette (les deux dernières seulement si elles servent).
struct LabelRows: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let total = model.labelCounts.values.reduce(0, +)
        row(.labeled(nil), title: L("label.all"), symbol: "checkmark.circle", color: Theme.green, count: total)
        ForEach(FlagLabel.allCases.filter { $0.rawValue <= 5 || (model.labelCounts[$0] ?? 0) > 0 }, id: \.self) { label in
            row(.labeled(label), title: LabelNames.name(label), symbol: "flag.fill", color: LabelLook.color(label), count: model.labelCounts[label] ?? 0,
                meaningful: true)
        }
    }

    private func row(_ box: MessageQuery.Box, title: String, symbol: String, color: Color, count: Int, meaningful: Bool = false) -> some View {
        let selected = model.box == box && !model.compose.outboxShown
        return Button { model.selectBox(box) } label: {
            HStack(spacing: 10) {
                Tile(symbol: symbol, color: color, meaningful: meaningful)
                Text(title).font(Theme.font(13, selected ? .semibold : .regular)).foregroundStyle(Theme.textStrong).lineLimit(1)
                Spacer(minLength: 0)
                if count > 0 { Text(count.formatted()).font(Theme.font(12)).foregroundStyle(Theme.textMuted) }
            }
            .padding(.horizontal, 10)
            .frame(height: IconPrefs.shared.size.row)
            .rounded(selected ? ColorPrefs.shared.sidebarSelected : .clear, radius: Theme.R.row)
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Pastille d'étiquette dans la liste : drapeau, nom, puis l'échéance.
final class LabelPillView: NSView {
    private var label: FlagLabel?
    private var due: (text: String, soon: Bool)?
    var look = RowLook() { didSet { needsDisplay = true } }
    /// Sur une ligne colorée, le nom peut être retiré : seule l'échéance reste.
    private var showsName: Bool { !look.colored || ColorPrefs.shared.labelName }

    override var isFlipped: Bool { true }

    private static let font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
    private static let dueFont = NSFont.systemFont(ofSize: 10.5, weight: .medium)

    var accessibilityText: String? {
        guard let label else { return nil }
        return [LabelNames.name(label), due?.text].compactMap { $0 }.joined(separator: " ")
    }

    func show(_ label: FlagLabel?, due: Int64?) {
        self.label = label
        self.due = label != nil ? due.map { LabelLook.dueText($0) } : nil
        needsDisplay = true
    }

    private var nameWidth: CGFloat {
        guard let label else { return 0 }
        return ceil((LabelNames.name(label) as NSString).size(withAttributes: [.font: Self.font]).width)
    }

    var fittingWidth: CGFloat {
        guard label != nil else { return 0 }
        var width = showsName ? 7 + 10 + 4 + nameWidth + 7 : 0
        if let due { width += (showsName ? 6 : 0) + (due.soon ? 10 : 0) + ceil((due.text as NSString).size(withAttributes: [.font: Self.dueFont]).width) }
        return width
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let label else { return }
        let style = ColorPrefs.shared.style(.list)
        let tile = (style == .neutral ? ColorStyle.soft : style).tile(LabelLook.color(label))
        let pillWidth = showsName ? 7 + 10 + 4 + nameWidth + 7 : 0
        if showsName {
            let fill = look.solid?.ink.withAlphaComponent(0.12) ?? (look.tint != nil ? LabelRowColors.chip : NSColor(tile.fill))
            let color = look.solid?.ink ?? look.tint.map(LabelRowColors.chipInk) ?? NSColor(tile.ink)
            fill.setFill()
            NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: pillWidth, height: bounds.height), xRadius: 8, yRadius: 8).fill()
            if let flag = NSImage(systemSymbolName: "flag.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 8.5, weight: .semibold).applying(.init(paletteColors: [color]))) {
                flag.draw(in: NSRect(x: 7, y: (bounds.height - 10) / 2, width: 10, height: 10))
            }
            (LabelNames.name(label) as NSString).draw(at: NSPoint(x: 21, y: 1.5), withAttributes: [.font: Self.font, .foregroundColor: color])
        }
        guard let due else { return }
        var x = showsName ? pillWidth + 6 : 0
        let muted = look.solid?.ink.withAlphaComponent(0.75) ?? (look.tint != nil ? LabelRowColors.quiet : NSColor(Theme.textMuted))
        if due.soon {
            (look.solid?.ink ?? Theme.hex(0xEEB0AD)).setFill()
            NSBezierPath(ovalIn: NSRect(x: x, y: bounds.height / 2 - 3, width: 6, height: 6)).fill()
            x += 10
        }
        (due.text as NSString).draw(at: NSPoint(x: x, y: 1.5), withAttributes: [.font: Self.dueFont, .foregroundColor: muted])
    }
}
