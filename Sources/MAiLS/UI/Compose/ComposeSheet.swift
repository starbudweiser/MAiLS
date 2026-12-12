import MAiLSCore
import SwiftUI

enum ComposeField { case to, cc, bcc, subject, body }
enum FindField { case query, replacement }

/// La vue de texte du message, pour la recherche et le surlignage.
@MainActor
final class TextViewHandle {
    private weak var found: NSTextView?
    func set(_ view: NSTextView) { found = view }
    func view(showing text: String?) -> NSTextView? { found }
}

/// Écrire, répondre, transférer (maquette `maquettes/redaction.html`, disposition A « Cartes »).
struct ComposeSheet: View {
    @Environment(AppModel.self) private var model
    /// Disposition verticale : le panneau monte du bas, sous le message (maquette `affichage_vertical.html`, A).
    var vertical = false
    @FocusState private var focus: ComposeField?
    private var state: ComposeState { model.compose }
    @State private var showCopies = false
    @State private var preview: String?
    @State private var previewPaper = "#ffffff"
    @State private var previewSize = CGSize(width: 0, height: 150)
    @State private var pickingDate = false
    @State private var date = Date().addingTimeInterval(3600)
    /// Des fichiers survolent le panneau : il s'encadre pour dire qu'on peut les déposer.
    @State private var dropping = false
    // Chercher et remplacer dans le texte.
    @State private var findQuery = ""
    @State private var replacement = ""
    @State private var findOptions = TextSearch.Options()
    @State private var findIndex = 0
    @State private var bodyView = TextViewHandle()
    @FocusState private var findFocus: FindField?

    private var shape: UnevenRoundedRectangle {
        vertical
            ? UnevenRoundedRectangle(topLeadingRadius: Theme.R.sheet, bottomLeadingRadius: Theme.R.panel,
                                     bottomTrailingRadius: Theme.R.panel, topTrailingRadius: Theme.R.sheet, style: .continuous)
            : UnevenRoundedRectangle(topLeadingRadius: Theme.R.sheet, bottomLeadingRadius: Theme.R.sheet, style: .continuous)
    }

    /// Sous la ligne repliée de la liste et le message (32 % de la carte), avec un léger recouvrement.
    private var verticalHeight: CGFloat {
        let window = LayoutPrefs.shared.window.height
        let card = window - Theme.M.cardTop - Theme.M.margin
        let top = Theme.M.cardTop + LayoutPrefs.foldedListHeight + LayoutPrefs.writingReaderHeight(card: card) - 12
        // Dans une fenêtre basse, le panneau garde de quoi écrire (560 pt) et recouvre alors une part du message.
        return min(max(560, window - Theme.M.margin - top), window - Theme.M.cardTop - Theme.M.margin)
    }

    private var verticalLeading: CGFloat {
        model.sidebarHidden ? Theme.M.margin : Theme.M.margin * 2 + Theme.M.panelWidth
    }

    var body: some View {
        ZStack(alignment: vertical ? .bottom : .trailing) {
            // En vertical, pas de voile : le message auquel on répond reste lisible et défilable au-dessus.
            if !vertical { Color.black.opacity(0.18).contentShape(Rectangle()).ignoresSafeArea() }
            VStack(spacing: 8) {
                header
                switch state.previewLayout {
                case .write: writingColumn
                case .preview: RecipientPreviewPane()
                case .split:
                    HStack(alignment: .top, spacing: 10) {
                        VStack(spacing: 8) { writingColumn }.frame(maxWidth: .infinity)
                        RecipientPreviewPane().frame(maxWidth: .infinity)
                    }
                    .frame(maxHeight: .infinity)
                }
                if let error = state.error {
                    Text(error).font(Theme.font(12)).foregroundStyle(Theme.warning)
                        .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 8)
                }
                footer
            }
            // Pendant un dépôt, le contenu s'efface fortement derrière l'invitation (demandé par Stéphan le 07/12/2026).
            .opacity(dropping ? 0.18 : 1)
            .animation(.easeOut(duration: 0.15), value: dropping)
            .padding(12)
            .frame(width: vertical ? nil : (state.previewLayout == .split ? 1080 : 640))
            .animation(.easeOut(duration: 0.18), value: state.previewLayout)
            .frame(maxWidth: vertical ? .infinity : nil, maxHeight: vertical ? nil : .infinity)
            .frame(height: vertical ? verticalHeight : nil, alignment: .top)
            .clipped()
            .background(shape.fill(Theme.floating))
            .overlay {
                if dropping {
                    shape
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
            .shadow(color: .black.opacity(0.35), radius: 24, x: vertical ? 0 : -6, y: vertical ? -6 : 0)
            .padding(.leading, vertical ? verticalLeading : 0)
            .padding([.trailing, .bottom], vertical ? Theme.M.margin : 0)
            if let asked = state.askingAttachment {
                ConfirmDialog(title: L("outbox.attachment.title"), message: L("outbox.attachment.message"), confirm: L("outbox.attachment.confirm"),
                              cancel: L("remove.cancel"),
                              onConfirm: { state.askingAttachment = nil; model.send(at: asked, ignoringReminder: true) },
                              onCancel: { state.askingAttachment = nil })
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: vertical ? .bottom : .trailing)
        .task {
            showCopies = !(state.draft?.cc.isEmpty ?? true) || !(state.draft?.bcc ?? "").isEmpty
            focus = state.draft?.to.isEmpty == true ? .to : .body
            // Le texte est une vue AppKit : elle prend le curseur elle-même.
            try? await Task.sleep(for: .milliseconds(60))
            if focus == .body { focusBody() }
        }
        // La signature telle qu'elle partira ; recalculée quand on en change.
        .task(id: state.draft?.signatureID) {
            let id = state.draft?.signatureID
            previewPaper = state.signatures.first { $0.id == id }.map { SignatureRenderer.previewPaper($0.content) } ?? "#ffffff"
            previewSize.width = 0
            preview = model.rendered(id)?.selfContainedHTML
        }
        .accessibilityAddTraits(.isModal)
        .onChange(of: focus) { _, now in if now == .body { focusBody() } }
        .onChange(of: state.findTick) { findFocus = .query; repaint() }
        .onChange(of: findQuery) { findIndex = 0; repaint(scroll: true) }
        .onChange(of: findOptions) { findIndex = 0; repaint(scroll: true) }
        // La vue de texte reçoit le nouveau texte un tour plus tard : on surligne après elle.
        .onChange(of: state.draft?.body) { Task { try? await Task.sleep(for: .milliseconds(80)); repaint() } }
        .onChange(of: state.findOpen) { _, open in if !open { paint([], current: nil) } }
    }

    // MARK: Chercher et remplacer

    private var hits: [NSRange] {
        guard state.findOpen else { return [] }
        return TextSearch.ranges(of: findQuery, in: state.draft?.body ?? "", options: findOptions)
    }

    private var findBar: some View {
        let found = hits
        let current = found.isEmpty ? 0 : min(findIndex, found.count - 1)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                findField("magnifyingglass", text: $findQuery, prompt: L("compose.find.prompt"), field: .query,
                          trailing: findQuery.isEmpty ? "" : found.isEmpty ? L("compose.find.none") : L("compose.find.count", current + 1, found.count))
                IconButton(symbol: "chevron.left", label: L("compose.find.previous"), size: 30, radius: Theme.R.button, fill: Theme.floatingControl, stroked: false) { step(-1) }
                    .disabled(found.isEmpty)
                IconButton(symbol: "chevron.right", label: L("compose.find.next"), size: 30, radius: Theme.R.button, fill: Theme.floatingControl, stroked: false) { step(1) }
                    .disabled(found.isEmpty)
                IconButton(symbol: "xmark", label: L("compose.find.close"), size: 30, radius: Theme.R.button, fill: Theme.floatingControl, stroked: false) { closeFind() }
            }
            if state.findWithReplace {
                HStack(spacing: 8) {
                    findField("arrow.triangle.2.circlepath", text: $replacement, prompt: L("compose.replace.prompt"), field: .replacement, trailing: "")
                    Button(L("compose.replace.current")) { replaceCurrent() }.buttonStyle(FlatButtonStyle(compact: true)).disabled(found.isEmpty)
                    Button(L("compose.replace.all")) { replaceAll() }.buttonStyle(FlatButtonStyle(compact: true)).disabled(found.isEmpty)
                }
            }
            HStack(spacing: 14) {
                check(L("compose.find.case"), on: findOptions.caseSensitive) { findOptions.caseSensitive.toggle() }
                check(L("compose.find.word"), on: findOptions.wholeWord) { findOptions.wholeWord.toggle() }
            }
            .padding(.leading, 2)
        }
        .padding(8)
        .rounded(Theme.field, radius: Theme.R.row)
    }

    private func findField(_ symbol: String, text: Binding<String>, prompt: String, field: FindField, trailing: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(Theme.font(12)).foregroundStyle(Theme.textMuted).accessibilityHidden(true)
            TextField("", text: text, prompt: Text(prompt))
                .textFieldStyle(.plain).font(Theme.font(12.5)).foregroundStyle(Theme.textStrong)
                .focused($findFocus, equals: field)
                .accessibilityLabel(prompt)
                .onKeyPress(.return, phases: .down) { press in
                    if field == .replacement { replaceCurrent() } else { step(press.modifiers.contains(.shift) ? -1 : 1) }
                    return .handled
                }
                .onKeyPress(.escape) { closeFind(); return .handled }
            if !trailing.isEmpty { Text(trailing).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted).fixedSize() }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .frame(maxWidth: .infinity)
        .rounded(Theme.floatingControl, radius: Theme.R.button)
    }

    private func check(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "checkmark").font(Theme.font(8, .bold)).foregroundStyle(on ? Theme.textStrong : .clear)
                    .frame(width: 13, height: 13)
                    .background(RoundedRectangle(cornerRadius: 3).fill(on ? ColorStyle.switchTint : Theme.floatingControl))
                Text(title).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func step(_ delta: Int) {
        let count = hits.count
        guard count > 0 else { return }
        findIndex = ((min(findIndex, count - 1) + delta) % count + count) % count
        repaint(scroll: true)
    }

    /// Remplacement dans la vue de texte : la mise en forme du mot remplacé est gardée, ⌘Z annule.
    private func replace(_ ranges: [NSRange]) {
        guard let view = bodyView.view(showing: nil), let storage = view.textStorage else { return }
        for range in ranges.sorted(by: { $0.location > $1.location }) where NSMaxRange(range) <= storage.length {
            guard view.shouldChangeText(in: range, replacementString: replacement) else { continue }
            storage.replaceCharacters(in: range, with: replacement)
            view.didChangeText()
        }
    }

    private func replaceCurrent() {
        let found = hits
        guard !found.isEmpty else { return }
        let index = min(findIndex, found.count - 1)
        replace([found[index]])
        // Le suivant prend la place du remplacé.
        findIndex = index
    }

    private func replaceAll() {
        let found = hits
        guard !found.isEmpty else { return }
        replace(found)
        model.showSendToast(L("compose.replace.done", found.count))
    }

    private func focusBody() {
        guard let view = bodyView.view(showing: nil) else { return }
        view.window?.makeFirstResponder(view)
    }

    private func closeFind() {
        state.findOpen = false
        findFocus = nil
        focus = .body
    }

    private func repaint(scroll: Bool = false) {
        let found = hits
        let current = found.isEmpty ? nil : min(findIndex, found.count - 1)
        paint(found, current: current)
        // Pas de sélection : sa couleur couvrirait le surlignage du résultat courant.
        if scroll, let current, let view = bodyView.view(showing: nil) { view.scrollRangeToVisible(found[current]) }
    }

    /// Surligne les résultats dans la vue de texte, sans toucher au texte lui-même.
    private func paint(_ ranges: [NSRange], current: Int?) {
        guard let view = bodyView.view(showing: state.draft?.body) else { return }
        let length = (view.string as NSString).length
        if let layout = view.textLayoutManager, let content = layout.textContentManager {
            layout.removeRenderingAttribute(.backgroundColor, for: content.documentRange)
            layout.removeRenderingAttribute(.foregroundColor, for: content.documentRange)
            for (index, range) in ranges.enumerated() where NSMaxRange(range) <= length {
                guard let start = content.location(content.documentRange.location, offsetBy: range.location),
                      let end = content.location(start, offsetBy: range.length),
                      let textRange = NSTextRange(location: start, end: end) else { continue }
                layout.addRenderingAttribute(.backgroundColor, value: index == current ? Theme.findCurrent : Theme.findHit, for: textRange)
                if index == current { layout.addRenderingAttribute(.foregroundColor, value: Theme.findCurrentInk, for: textRange) }
            }
            // Après un remplacement, la vue a déjà redessiné : on lui redemande.
            layout.textViewportLayoutController.layoutViewport()
            view.setNeedsDisplay(view.visibleRect)
        } else if let manager = view.layoutManager {
            let all = NSRange(location: 0, length: length)
            manager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: all)
            manager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: all)
            for (index, range) in ranges.enumerated() where NSMaxRange(range) <= length {
                manager.addTemporaryAttribute(.backgroundColor, value: index == current ? Theme.findCurrent : Theme.findHit, forCharacterRange: range)
                if index == current { manager.addTemporaryAttribute(.foregroundColor, value: Theme.findCurrentInk, forCharacterRange: range) }
            }
        }
    }

    /// Champs, texte et pièces jointes : tout ce qui sert à écrire.
    @ViewBuilder private var writingColumn: some View {
        fields.zIndex(1)
        if state.findOpen { findBar }
        textCard
        attachments
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text(L("compose.title")).font(Theme.font(15, .bold)).foregroundStyle(Theme.textStrong)
            Text(L("compose.subtitle")).font(Theme.font(11)).foregroundStyle(Theme.textMuted)
            Spacer()
            Segmented(options: PreviewLayout.allCases, selection: state.previewLayout, label: { L("compose.preview.layout.\($0.rawValue)") }) {
                state.previewLayout = $0
            }
            .help(L("compose.preview.help"))
            // ⇧⌘P : écrire ⇄ aperçu.
            Button("") { model.togglePreview() }
                .keyboardShortcut("p", modifiers: [.command, .shift]).frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
            Button { model.closeCompose() } label: {
                Image(systemName: "xmark").font(Theme.font(13)).foregroundStyle(Theme.textMuted)
                    .frame(width: 34, height: 34).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // « esc » ferme d'abord la liste des suggestions ou la barre de recherche.
            .keyboardShortcut(state.suggesting || state.findOpen ? nil : KeyboardShortcut.cancelAction)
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
            .zIndex(focus == .to ? 2 : 0)
            if showCopies {
                separator
                line(L("reader.cc")) { RecipientField(text: binding(\.cc), field: .cc, focus: $focus, label: L("reader.cc"), prompt: "") }
                    .zIndex(focus == .cc ? 2 : 0)
                separator
                line(L("compose.bcc")) {
                    RecipientField(text: Binding(get: { state.draft?.bcc ?? "" }, set: { state.draft?.bcc = $0.isEmpty ? nil : $0 }),
                                   field: .bcc, focus: $focus, label: L("compose.bcc"), prompt: "")
                }
                .zIndex(focus == .bcc ? 2 : 0)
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
            FormatBar(format: state.format, onAuto: { model.autoFormat() }, onImage: { model.insertImagesFromFiles() })
            Rectangle().fill(Theme.separator).frame(height: 0.5)
            ZStack(alignment: .topLeading) {
                RichEditor(handle: bodyView, format: state.format, prompt: L("compose.body.prompt"),
                           onFileDrag: { dropping = $0 }, onFiles: { model.attach($0) })
                if state.draft?.body.isEmpty ?? true {
                    Text(L("compose.body.prompt")).font(Theme.font(13.5)).foregroundStyle(Theme.textMuted)
                        .padding(.leading, 5).padding(.top, 4).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .frame(minHeight: 70, maxHeight: .infinity)
            .padding(.horizontal, 11).padding(.top, 10)
            // Sous le texte, au-dessus de la signature (maquette `apercu_pj.html`, A).
            if !previewItems.isEmpty {
                Rectangle().fill(Theme.separator).frame(height: 0.5).padding(.horizontal, 14).padding(.top, 8)
                ScrollView {
                    AttachmentPreviewStack(items: previewItems, style: AttachmentPrefs.shared.style, maxHeight: 220)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: previewZoneHeight)
            }
            if state.format.autoNotice { autoNotice }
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
            // Le message auquel on répond, sous la signature (maquette `citation.html`).
            if let quote = state.draft?.quote {
                QuoteCard(quote: quote).padding([.horizontal, .bottom], 10).layoutPriority(1)
            }
        }
        .frame(maxHeight: .infinity)
        .rounded(Theme.field, radius: Theme.R.row)
        .task(id: (state.draft?.attachments ?? []).map(AppModel.composeThumbKey).joined() + AttachmentPrefs.shared.style.rawValue) {
            await model.loadComposeThumbs(state.draft?.attachments ?? [])
        }
        // « Citer et répondre » sans réponse ouverte : l'extrait attend que le texte soit prêt.
        .task(id: state.pendingExcerpt) {
            guard let text = state.pendingExcerpt else { return }
            for _ in 0..<40 {
                if state.draft != nil, let editor = state.format.editor, editor.window != nil {
                    state.pendingExcerpt = nil
                    editor.insertExcerpt(text, attribution: model.excerptAttribution)
                    return
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
            state.pendingExcerpt = nil
        }
    }

    /// « Mise en page appliquée sur ce Mac » avec « Annuler » (maquette `mise_en_page.html`).
    private var autoNotice: some View {
        HStack(spacing: 10) {
            Image(systemName: "wand.and.stars").font(Theme.font(12)).foregroundStyle(ColorStyle.soft.primary.ink).accessibilityHidden(true)
            Text(L("format.auto.done")).font(Theme.font(12)).foregroundStyle(Theme.text)
            Spacer(minLength: 8)
            Button(L("format.auto.undo")) {
                bodyView.view(showing: nil)?.undoManager?.undo()
                state.format.autoNotice = false
            }
            .buttonStyle(FlatButtonStyle(compact: true))
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .rounded(Theme.floatingControl, radius: Theme.R.button)
        .padding(.horizontal, 10).padding(.bottom, 6)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button { model.attachFiles() } label: { Label(L("compose.attach"), systemImage: "paperclip") }
                .buttonStyle(FlatButtonStyle())
                .fixedSize()
            signatureMenu
            Button { state.discard() } label: { Image(systemName: "trash") }
                .buttonStyle(FlatButtonStyle())
                .accessibilityLabel(L("compose.discard"))
                .help(L("compose.discard"))
            Spacer()
            // Range le message dans le dossier Brouillons du compte, sur le serveur, et ferme le panneau.
            Button { model.saveDraftToServer() } label: { Text(L("compose.draft.save")) }
            .buttonStyle(FlatButtonStyle())
            .keyboardShortcut("s")
            .fixedSize()
            .help(L("compose.draft.help"))
            HStack(spacing: 1) {
                Button { model.send() } label: { Label(L("compose.send"), systemImage: "paperplane") }
                    .help(L("compose.send") + " (⇧⌘D)")
                    .buttonStyle(FlatButtonStyle(kind: .primary))
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                later
            }
            .fixedSize()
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

    /// Fichiers montrés en aperçu ; les autres gardent leur pastille, centrée sous le texte.
    private var previewItems: [AttachmentPreviewStack.Item] {
        guard AttachmentPrefs.shared.style != .none, let files = state.draft?.attachments else { return [] }
        return files.indices.compactMap { index in
            let file = files[index]
            guard file.contentID == nil else { return nil }  // une image placée dans le texte n'est plus une pièce jointe
            return model.composeThumbs[AppModel.composeThumbKey(file)].map { thumb in
                AttachmentPreviewStack.Item(id: "\(index)-\(file.filename)", name: file.filename, thumb: thumb,
                                            onOpen: { model.previewOutgoing(file) },
                                            onRemove: { state.draft?.attachments.remove(at: index) },
                                            onInsert: file.mimeType.hasPrefix("image/") ? { model.insertInText(attachmentAt: index) } : nil)
            }
        }
    }

    /// Hauteur des aperçus : leur taille réelle, 300 pt au plus (le texte garde sa place), défilement au-delà.
    private var previewZoneHeight: CGFloat {
        let items = previewItems
        let content: CGFloat
        if AttachmentPrefs.shared.style == .large {
            var total: CGFloat = -14
            for item in items {
                let size = item.thumb.image.size
                let width: CGFloat = min(560, size.width)
                let height: CGFloat = width * size.height / max(size.width, 1)
                total += min(220, height) + 34
            }
            content = total
        } else {
            let perRow = 3  // 150 pt et 14 d'écart dans les 584 pt utiles du panneau
            let rows = CGFloat((items.count + perRow - 1) / perRow)
            content = rows * 250 - 14
        }
        return min(300, content + 24)
    }

    @ViewBuilder private var attachments: some View {
        if let files = state.draft?.attachments {
            let shown = Set(previewItems.map(\.id))
            let rest = files.indices.filter { files[$0].contentID == nil && !shown.contains("\($0)-\(files[$0].filename)") }
            if !rest.isEmpty {
                WrapLayout(spacing: 8, centered: true) {
                    ForEach(rest, id: \.self) { index in chip(files[index], index) }
                }
                .frame(maxWidth: .infinity)
            }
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
        .contextMenu {
            if file.mimeType.hasPrefix("image/") {
                Button(L("compose.image.insert")) { model.insertInText(attachmentAt: index) }
            }
        }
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
    /// Suggestion surlignée dans la liste (flèches du clavier ou survol).
    @State private var highlighted = 0
    /// « esc » a fermé la liste ; elle revient à la prochaine lettre.
    @State private var dismissed = false
    @Environment(AppModel.self) private var model

    private var editing: Bool { focus.wrappedValue == field }
    private var composed: String { (chips + [input]).filter { !$0.isEmpty }.joined(separator: ", ") }
    private var suggestions: [ContactCandidate] {
        guard editing, !dismissed else { return [] }
        let taken = Set(chips.flatMap { Draft.addresses($0).valid.map(\.email) })
        return ContactDirectory.shared.suggestions(for: input, excluding: taken)
    }

    private func choose(_ candidate: ContactCandidate) {
        chips.append(candidate.formatted)
        input = ""
        highlighted = 0
    }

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
                .onKeyPress(.downArrow) {
                    let list = suggestions
                    guard !list.isEmpty else { return .ignored }
                    highlighted = min(highlighted + 1, list.count - 1)
                    return .handled
                }
                .onKeyPress(.upArrow) {
                    guard !suggestions.isEmpty else { return .ignored }
                    highlighted = max(highlighted - 1, 0)
                    return .handled
                }
                .onKeyPress(.return) { pickHighlighted() }
                .onKeyPress(.tab) { pickHighlighted() }
                .onKeyPress(.escape) {
                    guard !suggestions.isEmpty else { return .ignored }
                    dismissed = true
                    return .handled
                }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { focus.wrappedValue = field }
        // La liste se pose juste sous le champ, quelle que soit sa hauteur (pastilles sur plusieurs lignes).
        .overlay(alignment: .topLeading) {
            let list = suggestions
            if !list.isEmpty {
                GeometryReader { field in
                    SuggestionList(items: list, query: input, highlighted: min(highlighted, list.count - 1),
                                   hover: { highlighted = $0 }, choose: choose)
                        .offset(y: field.size.height + 4)
                }
            }
        }
        .onChange(of: suggestions.isEmpty) { _, empty in model.compose.suggesting = !empty }
        .onAppear(perform: load)
        // Brouillon repris ou rempli ailleurs.
        .onChange(of: text) { if text != composed { load() } }
        .onChange(of: input) { dismissed = false; highlighted = 0; split() }
        .onChange(of: chips) { text = composed }
        .onChange(of: editing) { _, now in if !now { commit() } }
    }

    private func pickHighlighted() -> KeyPress.Result {
        let list = suggestions
        guard !list.isEmpty else { return .ignored }
        choose(list[min(highlighted, list.count - 1)])
        return .handled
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
struct FlowLayout: Layout {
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

/// Adresses proposées sous le champ destinataire (maquette `maquettes/redaction_outils.html`, 1).
private struct SuggestionList: View {
    let items: [ContactCandidate]
    let query: String
    let highlighted: Int
    let hover: (Int) -> Void
    let choose: (ContactCandidate) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element) { index, item in row(item, on: index == highlighted)
                    .onHover { if $0 { hover(index) } }
                    .onTapGesture { choose(item) }
                }
            }
            Rectangle().fill(Theme.separator).frame(height: 0.5).padding(.top, 4)
            HStack(spacing: 12) {
                hint(["↑", "↓"], L("compose.suggest.choose"))
                hint(["↩"], L("compose.suggest.add"))
                hint(["esc"], L("compose.suggest.close"))
            }
            .padding(.horizontal, 8).padding(.top, 6).padding(.bottom, 3)
        }
        .padding(5)
        .frame(width: 360)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.floating))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.separator, lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 20, y: 10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("compose.suggest.label"))
    }

    private func row(_ item: ContactCandidate, on: Bool) -> some View {
        let selection = ColorPrefs.shared.selection
        let ink = Color(nsColor: selection.ink)
        let person = item.name ?? item.email
        let look = ColorPrefs.shared.style(.interface).tile(Theme.palette[Identicon.colorIndex(for: item.email, count: Theme.palette.count)])
        return HStack(spacing: 10) {
            Text(Identicon.initials(person)).font(Theme.font(10.5, .bold)).foregroundStyle(on ? ink : look.ink)
                .frame(width: 28, height: 28)
                .background(Circle().fill(on ? ink.opacity(0.12) : look.fill))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(marked(person)).font(Theme.font(13, .semibold)).foregroundStyle(on ? ink : Theme.textStrong).lineLimit(1)
                if item.name != nil {
                    Text(item.email).font(Theme.font(11.5)).foregroundStyle(on ? ink.opacity(0.8) : Theme.textMuted).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Text(item.label ?? L(item.source == .contacts ? "compose.suggest.contacts" : "compose.suggest.exchanged"))
                .font(Theme.font(10.5)).foregroundStyle(on ? ink.opacity(0.7) : Theme.textMuted).lineLimit(1)
        }
        .padding(.horizontal, 8)
        .frame(height: 44)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(on ? Color(nsColor: selection.fill) : .clear))
        .contentShape(Rectangle())
    }

    /// Les lettres tapées sont soulignées là où elles commencent un mot du nom.
    private func marked(_ text: String) -> AttributedString {
        var out = AttributedString(text)
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return out }
        var start = text.startIndex
        while let range = text.range(of: q, options: [.caseInsensitive, .diacriticInsensitive], range: start..<text.endIndex) {
            let atWord = range.lowerBound == text.startIndex || !text[text.index(before: range.lowerBound)].isLetter
            if atWord, let r = Range(range, in: out) {
                out[r].underlineStyle = .single
                break
            }
            start = range.upperBound
        }
        return out
    }

    private func hint(_ keys: [String], _ text: String) -> some View {
        HStack(spacing: 4) {
            ForEach(keys, id: \.self) { key in
                Text(key).font(Theme.font(10.5)).padding(.horizontal, 5).frame(height: 16)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Theme.floatingControl))
            }
            Text(text).font(Theme.font(11))
        }
        .foregroundStyle(Theme.textMuted)
    }
}

