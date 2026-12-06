import MAiLSCore
import SwiftUI

enum ComposeField { case to, cc, bcc, subject, body }

/// Écrire, répondre, transférer (maquette `maquettes/redaction.html`, disposition A « Cartes »).
struct ComposeSheet: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focus: ComposeField?
    private var state: ComposeState { model.compose }
    @State private var selection: TextSelection?
    @State private var showCopies = false
    @State private var preview: String?
    @State private var previewPaper = "#ffffff"
    @State private var previewSize = CGSize(width: 0, height: 150)
    @State private var pickingDate = false
    @State private var date = Date().addingTimeInterval(3600)
    /// Des fichiers survolent le panneau : il s'encadre pour dire qu'on peut les déposer.
    @State private var dropping = false

    var body: some View {
        ZStack(alignment: .trailing) {
            Color.black.opacity(0.18).contentShape(Rectangle()).ignoresSafeArea()
            VStack(spacing: 8) {
                header
                fields
                textCard
                attachments
                if let error = state.error {
                    Text(error).font(Theme.font(12)).foregroundStyle(Theme.warning)
                        .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 8)
                }
                footer
            }
            // Pendant un dépôt, le contenu se floute derrière l'invitation (demandé par Stéphan le 06/12/2026).
            .blur(radius: dropping ? 3 : 0)
            .animation(.easeOut(duration: 0.15), value: dropping)
            .padding(12)
            .frame(width: 640)
            .frame(maxHeight: .infinity)
            .background(UnevenRoundedRectangle(topLeadingRadius: Theme.R.sheet, bottomLeadingRadius: Theme.R.sheet, style: .continuous)
                .fill(Theme.floating))
            .overlay {
                if dropping {
                    UnevenRoundedRectangle(topLeadingRadius: Theme.R.sheet, bottomLeadingRadius: Theme.R.sheet, style: .continuous)
                        .strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
                        .overlay {
                            Label(L("compose.drop"), systemImage: "paperclip")
                                .font(Theme.font(13, .semibold)).foregroundStyle(Theme.textStrong)
                                .padding(.horizontal, 16).frame(height: 38)
                                .rounded(Theme.floatingControl, radius: Theme.R.button)
                        }
                        .allowsHitTesting(false)
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $dropping) { providers in
                for provider in providers {
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in
                        guard let url else { return }
                        Task { @MainActor in model.attach([url]) }
                    }
                }
                return true
            }
            .shadow(color: .black.opacity(0.35), radius: 24, x: -6)
            if let asked = state.askingAttachment {
                ConfirmDialog(title: L("outbox.attachment.title"), message: L("outbox.attachment.message"), confirm: L("outbox.attachment.confirm"),
                              cancel: L("remove.cancel"),
                              onConfirm: { state.askingAttachment = nil; model.send(at: asked, ignoringReminder: true) },
                              onCancel: { state.askingAttachment = nil })
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .task {
            showCopies = !(state.draft?.cc.isEmpty ?? true) || !(state.draft?.bcc ?? "").isEmpty
            focus = state.draft?.to.isEmpty == true ? .to : .body
            // Réponse ou transfert : on écrit au-dessus du texte repris, pas après lui.
            try? await Task.sleep(for: .milliseconds(60))
            if let body = state.draft?.body { selection = TextSelection(insertionPoint: body.startIndex) }
        }
        // La signature telle qu'elle partira ; recalculée quand on en change.
        .task(id: state.draft?.signatureID) {
            let id = state.draft?.signatureID
            previewPaper = state.signatures.first { $0.id == id }.map { SignatureRenderer.previewPaper($0.content) } ?? "#ffffff"
            previewSize.width = 0
            preview = model.rendered(id)?.selfContainedHTML
        }
        .accessibilityAddTraits(.isModal)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text(L("compose.title")).font(Theme.font(15, .bold)).foregroundStyle(Theme.textStrong)
            Text(L("compose.subtitle")).font(Theme.font(11)).foregroundStyle(Theme.textMuted)
            Spacer()
            Button { model.closeCompose() } label: {
                Image(systemName: "xmark").font(Theme.font(13)).foregroundStyle(Theme.textMuted)
                    .frame(width: 34, height: 34).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel(L("mailto.close"))
            .help(L("mailto.close"))
        }
        .padding(.leading, 8)
    }

    private var fields: some View {
        VStack(spacing: 0) {
            line(L("compose.from")) {
                sender
                Spacer(minLength: 0)
            }
            separator
            line(L("reader.to")) {
                RecipientField(text: binding(\.to), field: .to, focus: $focus, label: L("reader.to"), prompt: L("compose.to.prompt"))
                if !showCopies {
                    Button(L("compose.copies")) { showCopies = true; focus = .cc }
                        .buttonStyle(.plain).font(Theme.font(12)).foregroundStyle(Theme.textMuted).fixedSize()
                }
            }
            if showCopies {
                separator
                line(L("reader.cc")) { RecipientField(text: binding(\.cc), field: .cc, focus: $focus, label: L("reader.cc"), prompt: "") }
                separator
                line(L("compose.bcc")) {
                    RecipientField(text: Binding(get: { state.draft?.bcc ?? "" }, set: { state.draft?.bcc = $0.isEmpty ? nil : $0 }),
                                   field: .bcc, focus: $focus, label: L("compose.bcc"), prompt: "")
                }
            }
            separator
            line(L("mailto.subject")) {
                TextField("", text: binding(\.subject), prompt: Text(L("compose.subject.prompt")))
                    .textFieldStyle(.plain).font(Theme.font(13, .semibold)).foregroundStyle(Theme.textStrong)
                    .focused($focus, equals: .subject).accessibilityLabel(L("mailto.subject"))
            }
        }
        .rounded(Theme.field, radius: Theme.R.row)
    }

    private var textCard: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: binding(\.body), selection: $selection)
                    .font(Theme.font(13.5)).lineSpacing(5)
                    .scrollContentBackground(.hidden)
                    .focused($focus, equals: .body)
                    .accessibilityLabel(L("mailto.body"))
                if state.draft?.body.isEmpty ?? true {
                    Text(L("compose.body.prompt")).font(Theme.font(13.5)).foregroundStyle(Theme.textMuted)
                        .padding(.leading, 5).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .frame(minHeight: 70, maxHeight: .infinity)
            .padding(.horizontal, 11).padding(.top, 14)
            if let preview {
                // Fond blanc du message, sauf pour une signature qui peint le sien (pas de cadre blanc autour).
                SignatureWebView(html: preview, zoom: 0.8, paper: previewPaper, onSize: { previewSize = $0 })
                    .frame(maxWidth: previewPaper == "#ffffff" || previewSize.width == 0 ? .infinity : previewSize.width)
                    .frame(height: min(max(previewSize.height, 60), 220))
                    .background(Color(nsColor: NSColor(hexString: previewPaper) ?? .white))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.R.button, style: .continuous))
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(L("compose.signature"))
            }
        }
        .frame(maxHeight: .infinity)
        .rounded(Theme.field, radius: Theme.R.row)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button { model.attachFiles() } label: { Label(L("compose.attach"), systemImage: "paperclip") }
                .buttonStyle(FlatButtonStyle())
            signatureMenu
            Button { state.discard() } label: { Image(systemName: "trash") }
                .buttonStyle(FlatButtonStyle())
                .accessibilityLabel(L("compose.discard"))
                .help(L("compose.discard"))
            Spacer()
            HStack(spacing: 1) {
                Button { model.send() } label: { Label(L("compose.send") + "  ⇧⌘D", systemImage: "paperplane") }
                    .buttonStyle(FlatButtonStyle(kind: .primary))
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                later
            }
        }
    }

    private var signatureMenu: some View {
        let name = state.signatures.first { $0.id == state.draft?.signatureID }?.name ?? L("compose.noSignature")
        return Menu {
            Button(L("compose.noSignature")) { state.draft?.signatureID = nil }
            ForEach(state.signatures) { one in Button(one.name) { state.draft?.signatureID = one.id } }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "signature")
                Text(name).lineLimit(1)
                Image(systemName: "chevron.down").font(Theme.font(9, .semibold))
            }
        }
        .menuStyle(.button).buttonStyle(FlatButtonStyle()).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(L("compose.signature") + " : " + name)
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

    @ViewBuilder private var sender: some View {
        if model.accounts.count > 1 {
            Menu {
                ForEach(model.accounts, id: \.secretKey) { account in
                    Button(account.emailAddress) { state.draft?.accountKey = account.secretKey }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(model.composeAccount?.emailAddress ?? "")
                    Image(systemName: "chevron.down").font(Theme.font(9, .semibold))
                }
                .font(Theme.font(12)).foregroundStyle(Theme.text)
                .padding(.horizontal, 10).frame(height: 28)
                .rounded(Theme.floatingControl, radius: Theme.R.button)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        } else {
            Text(model.composeAccount?.emailAddress ?? "").font(Theme.font(12.5)).foregroundStyle(Theme.textStrong).textSelection(.enabled)
        }
    }

    @ViewBuilder private var attachments: some View {
        if let files = state.draft?.attachments, !files.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(files.indices, id: \.self) { index in chip(files[index], index) }
                }
            }
            .scrollIndicators(.hidden)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func chip(_ file: OutgoingAttachment, _ index: Int) -> some View {
        let kind = String((file.filename as NSString).pathExtension.prefix(4)).uppercased()
        return HStack(spacing: 10) {
            Text(kind.isEmpty ? "•" : kind).font(Theme.font(9, .bold))
                .foregroundStyle(ColorPrefs.shared.style(.interface).tile(kind == "PDF" ? Theme.red : Theme.blue).ink)
                .frame(width: 28, height: 28).rounded(ColorPrefs.shared.style(.interface).tile(kind == "PDF" ? Theme.red : Theme.blue).fill, radius: Theme.R.tile)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(file.filename).font(Theme.font(12)).foregroundStyle(Theme.textStrong).lineLimit(1)
                Text(file.data.count.formatted(.byteCount(style: .file))).font(Theme.font(11)).foregroundStyle(Theme.textMuted)
            }
            Button { state.draft?.attachments.remove(at: index) } label: { Image(systemName: "xmark").foregroundStyle(Theme.textMuted) }
                .buttonStyle(.plain)
                .accessibilityLabel(L("compose.removeFile", file.filename))
        }
        .padding(.leading, 8).padding(.trailing, 12).padding(.vertical, 7)
        .rounded(Theme.floatingControl, radius: Theme.R.row)
    }

    private var separator: some View { Rectangle().fill(Theme.separator).frame(height: 0.5) }

    private func line<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) {
            Text(title).font(Theme.font(12)).foregroundStyle(Theme.textMuted).frame(width: 46, alignment: .leading).accessibilityHidden(true)
            content()
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 42)
    }
}

/// Destinataires en pastilles ; le dernier élément se saisit. La valeur reste un texte « a, b, c ».
private struct RecipientField: View {
    @Binding var text: String
    let field: ComposeField
    var focus: FocusState<ComposeField?>.Binding
    let label: String
    let prompt: String

    @State private var chips: [String] = []
    /// Ce qui est en cours de saisie, pas encore devenu pastille.
    @State private var input = ""

    private var editing: Bool { focus.wrappedValue == field }
    private var composed: String { (chips + [input]).filter { !$0.isEmpty }.joined(separator: ", ") }

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(Array(chips.enumerated()), id: \.offset) { index, one in chip(one, index) }
            TextField("", text: $input, prompt: chips.isEmpty ? Text(prompt) : nil)
                .textFieldStyle(.plain).font(Theme.font(12.5)).foregroundStyle(Theme.textStrong)
                .focused(focus, equals: field)
                .accessibilityLabel(label)
                .onSubmit(commit)
                .onKeyPress(.delete) {
                    guard input.isEmpty, !chips.isEmpty else { return .ignored }
                    chips.removeLast()
                    return .handled
                }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { focus.wrappedValue = field }
        .onAppear(perform: load)
        // Brouillon repris ou rempli ailleurs.
        .onChange(of: text) { if text != composed { load() } }
        .onChange(of: input) { split() }
        .onChange(of: chips) { text = composed }
        .onChange(of: editing) { _, now in if !now { commit() } }
    }

    private func load() {
        chips = Draft.segments(text).filter { !$0.isEmpty }
        input = ""
    }

    /// Une virgule ou un point-virgule transforme ce qui précède en pastilles.
    private func split() {
        let parts = Draft.segments(input)
        if parts.count > 1 {
            chips += parts.dropLast().filter { !$0.isEmpty }
            input = parts.last ?? ""
        }
        text = composed
    }

    private func commit() {
        let rest = input.trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty else { return }
        chips.append(rest)
        input = ""
    }

    private func chip(_ one: String, _ index: Int) -> some View {
        let parsed = Draft.addresses(one)
        let valid = parsed.invalid.isEmpty
        let address = parsed.valid.first
        let name = address.map { $0.name ?? $0.email } ?? one
        let look = ColorPrefs.shared.style(.interface).tile(valid ? Theme.indigo : Theme.red)
        return HStack(spacing: 6) {
            Text(Identicon.initials(name)).font(Theme.font(9, .bold)).foregroundStyle(look.ink)
                .frame(width: 18, height: 18)
                .background(Circle().fill(look.fill))
                .accessibilityHidden(true)
            Text(name).font(Theme.font(12)).foregroundStyle(valid ? Theme.text : Theme.warning).lineLimit(1)
            Button {
                if chips.indices.contains(index) { chips.remove(at: index) }
            } label: { Image(systemName: "xmark").font(Theme.font(9)).foregroundStyle(Theme.textMuted) }
                .buttonStyle(.plain)
                .accessibilityLabel(L("compose.removeFile", name))
        }
        .padding(.leading, 3).padding(.trailing, 8)
        .frame(height: 24)
        .background(Capsule().fill(Theme.floatingControl))
        .help(address?.email ?? one)
    }
}

/// Les pastilles passent à la ligne ; le dernier élément (la saisie) prend la place restante.
private struct FlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 400
        return CGSize(width: width, height: arrange(width, subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, arrange(bounds.width, subviews).frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.midY), anchor: .leading,
                       proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (frames: [CGRect], height: CGFloat) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0
        let row: CGFloat = 24
        for (index, view) in subviews.enumerated() {
            let last = index == subviews.count - 1
            let needed = min(last ? 140 : view.sizeThatFits(.unspecified).width, width)
            if x > 0, x + needed > width {
                x = 0
                y += row + spacing
            }
            let size = CGSize(width: last ? max(needed, width - x) : needed, height: row)
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
        }
        return (frames, y + row)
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
