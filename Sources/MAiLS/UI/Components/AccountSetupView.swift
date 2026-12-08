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
    /// Gmail : page de Google ou mot de passe d'application (maquette `maquettes/oauth.html`).
    @State private var method: Method = .page
    @State private var phase: Phase = .idle
    @State private var tokens: OAuthTokens?

    private enum Method: Hashable { case page, appPassword }
    private enum Phase: Equatable { case idle, waiting, verifying, ready }

    /// Connexion par la page du fournisseur pour ce service et ce choix.
    private var usesPage: Bool { preset.oauth != nil && (preset.secret == .oauth || method == .page) }
    private var provider: OAuthProvider { preset.oauth ?? .google }
    @FocusState private var field: Field?

    private enum Field { case label, address, password, imap, smtp }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("setup.title")).font(Theme.font(15, .bold)).foregroundStyle(Theme.textStrong)
            Text(L("setup.subtitle")).font(Theme.font(12)).foregroundStyle(Theme.textMuted).padding(.top, 3).padding(.bottom, 14)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(Array(ProviderPreset.all.enumerated()), id: \.element.id) { index, one in tile(one, index) }
            }
            if phase == .ready, let tokens {
                HStack(spacing: 10) {
                    Circle().fill(ColorStyle.soft.tile(Theme.green).fill).frame(width: 8, height: 8)
                    Text(L("setup.oauth.ready", provider.displayName, tokens.email ?? address)).font(Theme.font(12.5)).foregroundStyle(Theme.text)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12).frame(minHeight: 38)
                .rounded(Theme.floatingControl, radius: Theme.R.row)
                .padding(.top, 10)
            } else {
            VStack(spacing: 0) {
                if preset.oauth != nil, preset.secret != .oauth {
                    HStack(spacing: 0) {
                        Text(L("setup.method")).foregroundStyle(Theme.textMuted).frame(width: 96, alignment: .leading)
                        Segmented(options: [Method.page, .appPassword], selection: method,
                                  label: { $0 == .page ? L("setup.method.page", provider.displayName) : L("setup.kind.app") },
                                  onSelect: { method = $0; model.setupError = nil })
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 36)
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.separator).frame(height: 0.5) }
                }
                row(L("setup.name"), .label) { TextField("", text: $label, prompt: Text(preset.name)) }
                row(L("setup.address"), .address) { TextField("", text: $address).textContentType(.username) }
                if !usesPage {
                    row(L("setup.password"), .password) { SecureField("", text: $password).onSubmit(connect) }
                }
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
            }
            if !usesPage, let help = preset.helpURL, let url = URL(string: help) {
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
                if phase == .ready {
                    Button(L("setup.oauth.add"), action: addOAuthAccount)
                        .buttonStyle(FlatButtonStyle(kind: .primary)).keyboardShortcut(.defaultAction).disabled(busy)
                } else if usesPage {
                    Button(action: signIn) {
                        HStack(spacing: 8) {
                            let look = ColorStyle.soft.tile(provider == .google ? Theme.red : Theme.cyan)
                            Text(provider == .google ? "G" : "M").font(Theme.font(11, .bold)).foregroundStyle(look.ink)
                                .frame(width: 18, height: 18).rounded(look.fill, radius: 4).accessibilityHidden(true)
                            Text(L("setup.oauth.signIn", provider.displayName))
                        }
                    }
                    .buttonStyle(FlatButtonStyle(kind: .primary)).keyboardShortcut(.defaultAction).disabled(busy)
                } else {
                    Button(L("setup.connect"), action: connect)
                        .buttonStyle(FlatButtonStyle(kind: .primary))
                        .keyboardShortcut(.defaultAction)
                        .disabled(busy || preset.secret == .oauthLater)
                }
            }
            .padding(.top, 14)
        }
        .padding(.horizontal, 20).padding(.vertical, 18)
        .frame(width: 700)
        .overlay { if phase == .waiting || phase == .verifying { waitCard } }
        .onAppear(perform: fill)
        .onChange(of: preset.id) { phase = .idle; tokens = nil }
        .onChange(of: method) { phase = .idle; tokens = nil }
    }

    /// Pendant la connexion dans la fenêtre du fournisseur, puis pendant la vérification.
    private var waitCard: some View {
        ZStack {
            Theme.scrim.clipShape(RoundedRectangle(cornerRadius: Theme.R.sheet, style: .continuous))
            VStack(spacing: 6) {
                ProgressView().controlSize(.small).padding(.bottom, 4)
                Text(phase == .waiting ? L("setup.oauth.waiting", provider.displayName) : L("setup.oauth.verifying"))
                    .font(Theme.font(13.5, .semibold)).foregroundStyle(Theme.textStrong).multilineTextAlignment(.center)
                Text(phase == .waiting ? L("setup.oauth.waiting.help") : L("setup.oauth.verifying.help"))
                    .font(Theme.font(12)).foregroundStyle(Theme.textMuted).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if phase == .waiting {
                    Button(L("setup.cancel")) { OAuthSignIn.shared.cancel() }.buttonStyle(FlatButtonStyle()).padding(.top, 6)
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
            .frame(width: 380)
            .rounded(Theme.floating, radius: Theme.R.panel)
            .shadow(color: .black.opacity(0.35), radius: 14, y: 8)
        }
    }

    /// Le compte tel qu'il sera enregistré : l'adresse vient du fournisseur quand on l'a.
    private func oauthConfig(_ tokens: OAuthTokens) -> AccountConfig {
        let email = tokens.email ?? address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var config = preset.account(address: email, label: label)
        if let edited = model.editedAccount, edited.host == config.host, edited.emailAddress == config.emailAddress {
            config.username = edited.username
        }
        return config
    }

    private func signIn() {
        guard !busy, let oauth = preset.oauth else { return }
        model.setupError = nil
        busy = true
        phase = .waiting
        Task {
            defer { busy = false }
            do {
                let received = try await OAuthSignIn.shared.signIn(oauth, hint: address)
                guard received.email != nil || OutgoingMessage.isValid(address.trimmingCharacters(in: .whitespaces)) else {
                    phase = .idle
                    model.setupError = L("setup.error.address")
                    return
                }
                phase = .verifying
                if let problem = await model.verifyOAuth(oauthConfig(received), tokens: received) {
                    phase = .idle
                    model.setupError = problem
                    return
                }
                tokens = received
                phase = .ready
            } catch {
                phase = .idle
                model.setupError = AppModel.describeOAuth(error, provider: oauth)
            }
        }
    }

    private func addOAuthAccount() {
        guard !busy, let tokens else { return }
        busy = true
        Task {
            await model.saveAccount(oauthConfig(tokens), password: OAuthCredential.encode(tokens))
            busy = false
        }
    }

    private var servers: String {
        guard let smtp = preset.smtp else { return preset.imapHost }
        return "\(preset.imapHost) · 993 — \(smtp.host) · \(smtp.port)"
    }

    private var note: String { usesPage ? L("setup.oauth.note", provider.displayName) : L("setup.note.\(preset.id)") }

    private func tile(_ one: ProviderPreset, _ index: Int) -> some View {
        let name = one.secret == .manual ? L("setup.other") : one.name
        let kind = if let oauth = one.oauth { L("setup.kind.oauth", oauth.displayName) } else { switch one.secret {
        case .appPassword: L("setup.kind.app")
        case .password: L("setup.kind.password")
        case .oauthLater: L("setup.kind.later")
        case .manual: L("setup.kind.manual")
        case .oauth: L("setup.kind.oauth", "")
        } }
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
        // Un compte relié par la page du fournisseur s'y reconnecte (« Se reconnecter… »).
        let stored = (try? model.secrets.password(for: account.secretKey)) ?? nil
        method = stored.map(OAuthCredential.isOAuth) == false && preset.secret != .oauth ? .appPassword : .page
        field = usesPage ? .address : .password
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
