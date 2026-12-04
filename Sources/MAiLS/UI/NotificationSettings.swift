import AppKit
import MAiLSCore
import SwiftUI

/// Réglages › Notifications.
struct NotificationSettingsTab: View {
    @State private var notifier = Notifier.shared
    @State private var input = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            title(L("notify.system"))
            VStack(spacing: 0) { permissionRow }
                .surface(Theme.card, radius: Theme.R.panel)
            title(L("notify.alerts")).padding(.top, 8)
            VStack(spacing: 0) {
                row(L("notify.enable"), hint: L("notify.enable.hint")) {
                    toggle(L("notify.enable"), Binding(get: { notifier.settings.enabled }, set: { notifier.setEnabled($0) }))
                }
                separator
                row(L("notify.audience")) {
                    Segmented(options: NotificationSettings.Audience.allCases, selection: notifier.settings.audience,
                              label: { L("notify.audience.\($0.rawValue)") }, onSelect: { notifier.settings.audience = $0 })
                }
                separator
                row(L("notify.content")) {
                    Segmented(options: NotificationSettings.Content.allCases, selection: notifier.settings.content,
                              label: { L("notify.content.\($0.rawValue)") }, onSelect: { notifier.settings.content = $0 })
                }
                separator
                row(L("notify.sound")) { toggle(L("notify.sound"), $notifier.settings.sound) }
            }
            .surface(Theme.card, radius: Theme.R.panel)
            if notifier.settings.audience == .chosen {
                title(L("notify.chosen")).padding(.top, 8)
                VStack(spacing: 0) {
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(notifier.settings.chosen) { person in
                                row(person.name ?? person.address, hint: person.name == nil ? nil : person.address) {
                                    Button(L("notify.remove")) { notifier.settings.chosen.removeAll { $0.id == person.id } }
                                        .buttonStyle(FlatButtonStyle())
                                }
                                separator
                            }
                        }
                    }
                    .frame(maxHeight: 220)
                    .fixedSize(horizontal: false, vertical: notifier.settings.chosen.count < 5)
                    HStack(spacing: 10) {
                        TextField("", text: $input, prompt: Text(L("notify.address")))
                            .textFieldStyle(.plain).padding(.horizontal, 10).frame(height: 34)
                            .rounded(Theme.field, radius: Theme.R.button)
                            .accessibilityLabel(L("notify.address"))
                            .onSubmit(add)
                        Button(L("notify.add"), action: add).buttonStyle(FlatButtonStyle()).disabled(input.isEmpty)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                }
                .surface(Theme.card, radius: Theme.R.panel)
            }
        }
        .padding(.top, 8)
        .task { await notifier.refreshAuthorization() }
        // Au retour de Réglages Système, l'état est relu.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await notifier.refreshAuthorization() }
        }
    }

    private var permissionRow: some View {
        let allowed = notifier.permission == .allowed
        return row(L("notify.permission"), hint: allowed ? nil : L(notifier.permission == .notAsked ? "notify.notAsked" : "notify.denied")) {
            if allowed {
                Pill(text: L("notify.allowed"), color: Theme.green)
                Button(L("notify.openSystem")) { Notifier.openSystemSettings() }.buttonStyle(FlatButtonStyle())
            } else {
                Button(L("notify.activate")) { notifier.activate() }.buttonStyle(FlatButtonStyle(kind: .primary))
            }
        }
    }

    private func add() {
        if notifier.settings.choose(input) { input = "" }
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
                Text(title)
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
