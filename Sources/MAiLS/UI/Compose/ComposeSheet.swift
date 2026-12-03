import MAiLSCore
import SwiftUI

/// Écrire, répondre, transférer (maquette `maquettes/envoi_comptes.html`).
struct ComposeSheet: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focus: Field?
    private enum Field { case to, cc, subject, body }
    private var state: ComposeState { model.compose }
    @State private var selection: TextSelection?
    @State private var pickingDate = false
    @State private var date = Date().addingTimeInterval(3600)

    var body: some View {
        ZStack {
            Theme.scrim.contentShape(Rectangle())
            VStack(alignment: .leading, spacing: 0) {
                Text(L("compose.title")).font(Theme.font(15, .bold)).foregroundStyle(Theme.textStrong)
                Text(L("compose.subtitle")).font(Theme.font(12)).foregroundStyle(Theme.textMuted).padding(.top, 3).padding(.bottom, 14)
                row(L("compose.from")) { sender }
                row(L("reader.to")) { field(\.to, .to, label: L("reader.to")) }
                row(L("reader.cc")) { field(\.cc, .cc, label: L("reader.cc")) }
                row(L("mailto.subject")) { field(\.subject, .subject, label: L("mailto.subject")) }
                row(L("compose.signature")) { signaturePicker }
                TextEditor(text: binding(\.body), selection: $selection)
                    .font(Theme.font(13)).lineSpacing(4)
                    .scrollContentBackground(.hidden)
                    .focused($focus, equals: .body)
                    .frame(height: 230)
                    .padding(.vertical, 8).padding(.horizontal, -5)
                    .accessibilityLabel(L("mailto.body"))
                attachments
                if let error = state.error {
                    Text(error).font(Theme.font(12)).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
                }
                HStack(spacing: 8) {
                    Button(L("compose.attach")) { model.attachFiles() }.buttonStyle(FlatButtonStyle())
                    Button(L("compose.discard")) { state.discard() }.buttonStyle(FlatButtonStyle())
                    Spacer()
                    Button(L("mailto.close")) { model.closeCompose() }.buttonStyle(FlatButtonStyle())
                        .keyboardShortcut(.cancelAction)
                    Button(L("compose.send") + "  ⇧⌘D") { model.send() }
                        .buttonStyle(FlatButtonStyle(kind: .primary))
                        .keyboardShortcut("d", modifiers: [.command, .shift])
                    later
                }
                .padding(.top, 14)
            }
            .padding(.horizontal, 20).padding(.vertical, 18)
            .frame(width: 640)
            .floatingSurface()
            if let asked = state.askingAttachment {
                ConfirmDialog(title: L("outbox.attachment.title"), message: L("outbox.attachment.message"), confirm: L("outbox.attachment.confirm"),
                              cancel: L("remove.cancel"),
                              onConfirm: { state.askingAttachment = nil; model.send(at: asked, ignoringReminder: true) },
                              onCancel: { state.askingAttachment = nil })
            }
        }
        .task {
            focus = state.draft?.to.isEmpty == true ? .to : .body
            // Réponse ou transfert : on écrit au-dessus du texte repris, pas après lui.
            try? await Task.sleep(for: .milliseconds(60))
            if let body = state.draft?.body { selection = TextSelection(insertionPoint: body.startIndex) }
        }
        .accessibilityAddTraits(.isModal)
    }

    /// « Envoyer plus tard ».
    private var later: some View {
        Menu {
            ForEach(SendSchedule.presets(now: Date(), calendar: .current), id: \.date) { entry in
                Button(L("outbox.preset.\(entry.preset)") + " · " + entry.date.formatted(date: .omitted, time: .shortened)) {
                    model.send(at: entry.date)
                }
            }
            Button(L("outbox.preset.custom")) { date = Date().addingTimeInterval(3600); pickingDate = true }
        } label: {
            Image(systemName: "chevron.down").font(Theme.font(11, .semibold))
        }
        .menuStyle(.button).buttonStyle(FlatButtonStyle(kind: .primary)).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(L("outbox.later"))
        .help(L("outbox.later"))
        .popover(isPresented: $pickingDate) {
            VStack(alignment: .trailing, spacing: 12) {
                DatePicker(L("outbox.later"), selection: $date, in: Date()...).labelsHidden().datePickerStyle(.graphical)
                Button(L("outbox.schedule")) {
                    pickingDate = false
                    model.send(at: max(date, Date().addingTimeInterval(60)))
                }
                .buttonStyle(FlatButtonStyle(kind: .primary))
            }
            .padding(14)
        }
    }

    private func binding(_ path: WritableKeyPath<Draft, String>) -> Binding<String> {
        Binding(get: { state.draft?[keyPath: path] ?? "" }, set: { state.draft?[keyPath: path] = $0 })
    }

    private func field(_ path: WritableKeyPath<Draft, String>, _ id: Field, label: String) -> some View {
        TextField("", text: binding(path)).textFieldStyle(.plain).foregroundStyle(Theme.textStrong)
            .focused($focus, equals: id).accessibilityLabel(label)
    }

    @ViewBuilder private var sender: some View {
        if model.accounts.count > 1 {
            Picker(L("compose.from"), selection: Binding(get: { state.draft?.accountKey ?? model.account?.secretKey ?? "" },
                                                        set: { state.draft?.accountKey = $0 })) {
                ForEach(model.accounts, id: \.secretKey) { Text($0.emailAddress).tag($0.secretKey) }
            }
            .labelsHidden().fixedSize()
        } else {
            Text(model.composeAccount?.emailAddress ?? "").foregroundStyle(Theme.textStrong).textSelection(.enabled)
        }
    }

    private var signaturePicker: some View {
        Picker(L("compose.signature"), selection: Binding(get: { state.draft?.signatureID }, set: { state.draft?.signatureID = $0 })) {
            Text(L("compose.noSignature")).tag(Int64?.none)
            ForEach(state.signatures) { Text($0.name).tag(Int64?.some($0.id)) }
        }
        .labelsHidden().fixedSize()
    }

    @ViewBuilder private var attachments: some View {
        if let files = state.draft?.attachments, !files.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(files.indices, id: \.self) { index in
                        HStack(spacing: 6) {
                            Text(files[index].filename).lineLimit(1)
                            Text(files[index].data.count.formatted(.byteCount(style: .file))).foregroundStyle(Theme.textMuted)
                            Button { state.draft?.attachments.remove(at: index) } label: { Image(systemName: "xmark") }
                                .buttonStyle(.plain)
                                .accessibilityLabel(L("compose.removeFile", files[index].filename))
                        }
                        .font(Theme.font(12))
                        .padding(.horizontal, 10).frame(height: 28)
                        .rounded(Theme.floatingControl, radius: Theme.R.button)
                    }
                }
            }
        }
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 0) {
            Text(title).foregroundStyle(Theme.textMuted).frame(width: 76, alignment: .leading).accessibilityHidden(true)
            content()
            Spacer(minLength: 0)
        }
        .font(Theme.font(12.5))
        .frame(minHeight: 36)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.separator).frame(height: 0.5) }
    }
}

/// « Message envoyé », en bas de la fenêtre.
struct SentToast: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let text = model.compose.toast, model.countingDown == nil {
            HStack(spacing: 10) {
                Image(systemName: "paperplane.fill").foregroundStyle(Theme.success).accessibilityHidden(true)
                Text(text).font(Theme.font(13, .medium)).foregroundStyle(Theme.textStrong)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .floatingSurface()
            .padding(.bottom, 14)
        }
    }
}
