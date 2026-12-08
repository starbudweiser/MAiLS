import SwiftUI

/// Sections de la barre latérale, déplaçables et repliables (maquette `maquettes/sections_barre.html`).
enum SidebarSection: String, CaseIterable, Identifiable {
    case boxes, labels, filters, pinned, folders
    var id: String { rawValue }
}

/// Ordre et sections repliées, retenus d'un lancement à l'autre.
@MainActor
@Observable
final class SidebarLayout {
    static let shared = SidebarLayout()

    private(set) var order: [SidebarSection]
    private(set) var collapsed: Set<SidebarSection>

    private init() {
        let saved = (UserDefaults.standard.stringArray(forKey: "sidebar.order") ?? []).compactMap(SidebarSection.init)
        // Une section ajoutée par une version future se range à la fin.
        order = saved + SidebarSection.allCases.filter { !saved.contains($0) }
        collapsed = Set((UserDefaults.standard.stringArray(forKey: "sidebar.collapsed") ?? []).compactMap(SidebarSection.init))
    }

    func isCollapsed(_ section: SidebarSection) -> Bool { collapsed.contains(section) }

    func toggle(_ section: SidebarSection) {
        if collapsed.contains(section) { collapsed.remove(section) } else { collapsed.insert(section) }
        save()
    }

    func collapseAll() { collapsed = Set(SidebarSection.allCases); save() }
    func expandAll() { collapsed = []; save() }
    func resetOrder() { order = SidebarSection.allCases; save() }

    /// Place `section` au rang `index` de l'ordre final.
    func move(_ section: SidebarSection, to index: Int) {
        var list = order.filter { $0 != section }
        list.insert(section, at: max(0, min(index, list.count)))
        order = list
        save()
    }

    private func save() {
        UserDefaults.standard.set(order.map(\.rawValue), forKey: "sidebar.order")
        UserDefaults.standard.set(collapsed.map(\.rawValue).sorted(), forKey: "sidebar.collapsed")
    }
}

/// Cadre de chaque section dans la liste, pour savoir où tombera celle qu'on déplace.
struct SectionFramesKey: PreferenceKey {
    static let defaultValue: [SidebarSection: CGRect] = [:]
    static func reduce(value: inout [SidebarSection: CGRect], nextValue: () -> [SidebarSection: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Titre d'une section : poignée ⋮⋮ au survol à gauche, total des non-lus quand elle est repliée, flèche à droite.
/// Un clic replie ou déplie ; la poignée (ou un appui long sur le titre) la déplace.
struct SidebarSectionHeader<Trailing: View>: View {
    let section: SidebarSection
    let title: String
    var total: Int = 0
    /// Déplacement vertical depuis le début du geste, puis lâcher.
    let onDrag: (CGFloat) -> Void
    let onEnd: () -> Void
    @ViewBuilder var trailing: () -> Trailing
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var layout: SidebarLayout { SidebarLayout.shared }
    private var collapsed: Bool { layout.isCollapsed(section) }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "line.3.horizontal")
                .font(Theme.font(9, .bold)).foregroundStyle(Theme.textMuted)
                .frame(width: 14, height: 20).contentShape(Rectangle())
                .opacity(hovering ? 1 : 0)
                .gesture(gripDrag)
                .help(L("sidebar.section.move"))
                .accessibilityHidden(true)
            Text(title).font(Theme.font(11, .semibold)).foregroundStyle(Theme.textMuted).lineLimit(1)
            Spacer(minLength: 8)
            if collapsed, total > 0, !hovering {
                Text(total.formatted()).font(Theme.font(11, .bold)).foregroundStyle(Theme.textMuted).transition(.opacity)
            }
            if !collapsed { trailing() }
            Image(systemName: "chevron.down")
                .font(Theme.font(9, .bold)).foregroundStyle(Theme.textMuted)
                .rotationEffect(.degrees(collapsed ? -90 : 0))
                .frame(width: 16, height: 20)
                .opacity(hovering || collapsed ? 1 : 0)
        }
        .padding(.leading, 6).padding(.trailing, 16)
        .padding(.top, 10).padding(.bottom, 3)
        .contentShape(Rectangle())
        .onHover { over in withAnimation(.easeOut(duration: 0.15)) { hovering = over } }
        .onTapGesture { withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { layout.toggle(section) } }
        .gesture(pressDrag)
        .contextMenu {
            Button(L("sidebar.section.collapseAll")) { withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { layout.collapseAll() } }
            Button(L("sidebar.section.expandAll")) { withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { layout.expandAll() } }
            Divider()
            Button(L("sidebar.section.resetOrder")) { withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { layout.resetOrder() } }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits([.isHeader, .isButton])
        .accessibilityValue(collapsed ? L("sidebar.section.collapsed") : L("sidebar.section.expanded"))
        .accessibilityAction { layout.toggle(section) }
    }

    private var gripDrag: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named("sidebarList"))
            .onChanged { onDrag($0.translation.height) }
            .onEnded { _ in onEnd() }
    }

    /// Appui long sur le titre, puis glisser.
    private var pressDrag: some Gesture {
        LongPressGesture(minimumDuration: 0.35)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named("sidebarList")))
            .onChanged { value in
                if case .second(true, let drag?) = value { onDrag(drag.translation.height) }
                else if case .second(true, nil) = value { onDrag(0) }
            }
            .onEnded { value in if case .second(true, _) = value { onEnd() } }
    }
}
