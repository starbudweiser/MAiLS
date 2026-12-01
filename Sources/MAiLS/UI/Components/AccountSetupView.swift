import AppKit
import SwiftUI

/// Ajout (ou remplacement) du compte iCloud, en feuille flottante. Le mot de passe d'application part directement au Trousseau.
struct AccountSetupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var username = ""
    @State private var password = ""
    @State private var busy = false
    @FocusState private var field: Field?

    private enum Field { case username, password }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("setup.title")).font(Theme.font(19, .bold)).foregroundStyle(Theme.textStrong)
            Text(branded: L("setup.explain"))
                .font(Theme.font(12.5)).foregroundStyle(Theme.textMuted).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6).padding(.bottom, 4)

            title(L("setup.address"))
            TextField("", text: $username)
                .textContentType(.username)
                .focused($field, equals: .username)
                .modifier(CapsuleField(fill: Theme.floatingControl, focused: field == .username))
                .accessibilityLabel(L("setup.address"))
            title(L("setup.password"))
            SecureField("", text: $password)
                .focused($field, equals: .password)
                .modifier(CapsuleField(fill: Theme.floatingControl, focused: field == .password))
                .accessibilityLabel(L("setup.password"))
                .onSubmit(connect)
            Button(L("setup.help")) {
                if let url = URL(string: "https://support.apple.com/102654") { NSWorkspace.shared.open(url) }
            }
            .buttonStyle(.plain)
            .font(Theme.font(12))
            .foregroundStyle(Theme.accent)
            .padding(.top, 10)

            if let error = model.setupError {
                Text(error).font(Theme.font(12)).foregroundStyle(Theme.danger).padding(.top, 12)
            }

            HStack(spacing: 8) {
                Spacer()
                if model.account != nil {
                    Button(L("setup.cancel")) { model.showSetup = false; dismiss() }
                        .buttonStyle(FlatButtonStyle()).keyboardShortcut(.cancelAction)
                }
                Button(L("setup.connect"), action: connect)
                    .buttonStyle(FlatButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .disabled(busy)
            }
            .padding(.top, 20)
        }
        .padding(.horizontal, 24).padding(.top, 24).padding(.bottom, 20)
        .frame(width: 460)
        .onAppear { username = model.account?.username ?? username }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(Theme.font(12, .semibold)).foregroundStyle(Theme.textMuted).padding(.top, 12).padding(.bottom, 6)
    }

    private func connect() {
        guard !busy else { return }
        busy = true
        Task {
            await model.saveAccount(username: username, password: password)
            busy = false
            if !model.showSetup { password = "" }
        }
    }
}
