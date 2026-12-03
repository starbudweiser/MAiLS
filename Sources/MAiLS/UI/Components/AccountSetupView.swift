import AppKit
import MAiLSCore
import SwiftUI

/// Ajouter ou corriger un compte (maquette `maquettes/envoi_comptes.html`, écran 5). Le mot de passe part au Trousseau.
struct AccountSetupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var preset = ProviderPreset.all[0]
    @State private var label = ""
    @State private var address = ""
    @State private var password = ""
    @State private var imapHost = ""
    @State private var smtpHost = ""
    @State private var smtpPort = 465
    @State private var busy = false
    @FocusState private var field: Field?

    private enum Field { case label, address, password, imap, smtp }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("setup.title")).font(Theme.font(15, .bold)).foregroundStyle(Theme.textStrong)
            Text(L("setup.subtitle")).font(Theme.font(12)).foregroundStyle(Theme.textMuted).padding(.top, 3).padding(.bottom, 14)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(Array(ProviderPreset.all.enumerated()), id: \.element.id) { index, one in tile(one, index) }
            }
            VStack(spacing: 0) {
                row(L("setup.name"), .label) { TextField("", text: $label, prompt: Text(preset.name)) }
                row(L("setup.address"), .address) { TextField("", text: $address).textContentType(.username) }
                row(L("setup.password"), .password) { SecureField("", text: $password).onSubmit(connect) }
                if preset.secret == .manual {
                    row("IMAP", .imap) { TextField("", text: $imapHost, prompt: Text("imap.example.com")) }
                    row("SMTP", .smtp) {
                        TextField("", text: $smtpHost, prompt: Text("smtp.example.com"))
                        Picker("SMTP", selection: $smtpPort) {
                            Text("465 · TLS").tag(465)
                            Text("587 · STARTTLS").tag(587)
                        }
                        .labelsHidden().fixedSize()
                    }
                } else {
                    HStack(spacing: 0) {
                        Text(L("setup.servers")).foregroundStyle(Theme.textMuted).frame(width: 96, alignment: .leading)
                        Text(servers).foregroundStyle(Theme.textStrong).lineLimit(1).textSelection(.enabled)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 36)
                }
            }
            .font(Theme.font(12.5))
            .textFieldStyle(.plain)
            .padding(.top, 10)

            Text(branded: note).font(Theme.font(11.5))
                .foregroundStyle(preset.secret == .oauthLater ? Theme.warning : Theme.textMuted)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
            if let help = preset.helpURL, let url = URL(string: help) {
                Button(L("setup.help")) { NSWorkspace.shared.open(url) }
                    .buttonStyle(.plain).font(Theme.font(12)).foregroundStyle(Theme.accent).padding(.top, 6)
            }
            if let error = model.setupError {
                Text(error).font(Theme.font(12)).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
            }

            HStack(spacing: 8) {
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                if !model.accounts.isEmpty {
                    Button(L("setup.cancel")) {
                        model.showSetup = false
                        model.editedAccount = nil
                        model.setupError = nil
                        dismiss()
                    }
                    .buttonStyle(FlatButtonStyle()).keyboardShortcut(.cancelAction)
                }
                Button(L("setup.connect"), action: connect)
                    .buttonStyle(FlatButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .disabled(busy || preset.secret == .oauthLater)
            }
            .padding(.top, 14)
        }
        .padding(.horizontal, 20).padding(.vertical, 18)
        .frame(width: 700)
        .onAppear(perform: fill)
    }

    private var servers: String {
        guard let smtp = preset.smtp else { return preset.imapHost }
        return "\(preset.imapHost) · 993 — \(smtp.host) · \(smtp.port)"
    }

    private var note: String { L("setup.note.\(preset.id)") }

    private func tile(_ one: ProviderPreset, _ index: Int) -> some View {
        let name = one.secret == .manual ? L("setup.other") : one.name
        let kind = switch one.secret {
        case .appPassword: L("setup.kind.app")
        case .password: L("setup.kind.password")
        case .oauthLater: L("setup.kind.later")
        case .manual: L("setup.kind.manual")
        }
        return Button {
            preset = one
            model.setupError = nil
        } label: {
            HStack(spacing: 10) {
                Text(String(name.prefix(1))).font(Theme.font(12, .bold)).foregroundStyle(.white)
                    .frame(width: 24, height: 24).rounded(Theme.palette[index % Theme.palette.count], radius: Theme.R.tile)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(Theme.font(13)).foregroundStyle(Theme.textStrong)
                    Text(kind).font(Theme.font(11)).foregroundStyle(Theme.textMuted).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .rounded(Theme.floatingControl, radius: Theme.R.row)
            .overlay(RoundedRectangle(cornerRadius: Theme.R.row, style: .continuous)
                .strokeBorder(preset.id == one.id ? Theme.accent : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(preset.id == one.id ? .isSelected : [])
    }

    private func row<Content: View>(_ title: String, _ id: Field, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 0) {
            Text(title).foregroundStyle(Theme.textMuted).frame(width: 96, alignment: .leading).accessibilityHidden(true)
            content().focused($field, equals: id).foregroundStyle(Theme.textStrong).accessibilityLabel(title)
        }
        .frame(minHeight: 36)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.separator).frame(height: 0.5) }
    }

    private func fill() {
        guard let account = model.editedAccount else {
            field = .address
            return
        }
        preset = ProviderPreset.matching(imapHost: account.host) ?? ProviderPreset.all.last ?? preset
        label = account.label
        address = account.emailAddress
        imapHost = account.host
        smtpHost = account.smtp?.host ?? ""
        smtpPort = Int(account.smtp?.port ?? 465)
        field = .password
    }

    private func connect() {
        guard !busy, preset.secret != .oauthLater else { return }
        let email = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !email.isEmpty, !password.isEmpty else { model.setupError = L("setup.error.empty"); return }
        var config: AccountConfig
        if preset.secret == .manual {
            let imap = imapHost.trimmingCharacters(in: .whitespaces).lowercased()
            let smtp = smtpHost.trimmingCharacters(in: .whitespaces).lowercased()
            guard !imap.isEmpty, !smtp.isEmpty, OutgoingMessage.isValid(email) else { model.setupError = L("setup.error.manual"); return }
            config = AccountConfig(label: label.isEmpty ? imap : label, host: imap, port: 993, useTLS: true, username: email)
            config.email = email
            config.smtp = SMTPEndpoint(host: smtp, port: UInt16(smtpPort), security: smtpPort == 465 ? .tls : .startTLS)
        } else {
            // iCloud accepte aussi le nom seul, sans « @icloud.com ».
            guard OutgoingMessage.isValid(email) || preset.id == "icloud" else { model.setupError = L("setup.error.address"); return }
            config = preset.account(address: email, label: label)
            if !email.contains("@") { config.email = nil }
        }
        // En correction, le compte garde son identifiant : on met à jour, on n'en crée pas un second.
        if let edited = model.editedAccount, edited.host == config.host, edited.emailAddress == config.emailAddress {
            config.username = edited.username
        }
        busy = true
        Task {
            await model.saveAccount(config, password: password)
            busy = false
            if !model.showSetup { password = "" }
        }
    }
}
