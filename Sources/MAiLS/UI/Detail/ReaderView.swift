import AppKit
import MAiLSCore
import SwiftUI

struct ReaderView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            switch model.reader {
            case .none:
                centered(model.hasBulk ? L("reader.selected", model.bulk.count) : L("reader.select"))
            case .loading:
                centered(L("reader.loading"))
            case .failed(let message):
                centered(L("reader.error", message), color: Theme.danger)
            case .ready(let message, let summary):
                MessageContent(message: message, summary: summary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func centered(_ text: String, color: Color = Theme.textSubtle) -> some View {
        Text(text).font(Theme.font(13)).foregroundStyle(color).multilineTextAlignment(.center).padding(24)
    }
}

private struct MessageContent: View {
    @Environment(AppModel.self) private var model
    let message: ReadableMessage
    let summary: MessageSummary
    @State private var webFailure: String?
    private var quoting: Bool { ComposeDefaults.quoteStyle == .excerpts && model.canAnswer }
    @Environment(\.centeredReader) private var centered

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Theme.separator).frame(height: 0.5)
            if model.isDraftOpen { draftBanner }
            if model.readerMode == .original {
                if let failure = webFailure {
                    Text(L("reader.error", failure)).font(Theme.font(13)).foregroundStyle(Theme.danger).padding(24)
                    Spacer()
                } else {
                    // Le bandeau de traduction reste visible au-dessus de la mise en page traduite.
                    if model.translation != .none { InsightCards().padding(.horizontal, 12).padding(.top, 12) }
                    if !message.attachments.isEmpty {
                        AttachmentStrip(attachments: message.attachments)
                            .padding(.horizontal, centered ? 0 : 12).padding(.top, 12)
                            .frame(maxWidth: centered ? LayoutPrefs.readerColumn - 48 : .infinity)
                            .frame(maxWidth: .infinity)
                    }
                    // L'e-mail garde son fond blanc (c'est le contenu de l'expéditeur), dans une carte arrondie.
                    OriginalWebView(html: AttachmentPreviewHTML.inject(model.translatedHTML ?? message.originalHTML,
                                                                       key: AppModel.thumbKey(folderID: folderID, uid: summary.uid),
                                                                       attachments: message.attachments, thumbs: thumbs,
                                                                       style: AttachmentPrefs.shared.style),
                                    linksEnabled: !model.linksDisabled,
                                    paper: ColorPrefs.shared.paper.hex,
                                    onQuote: quoting ? { model.quoteExcerpt($0) } : nil,
                                    onAttachment: { model.previewAttachment(position: $0, in: message.attachments) },
                                    onSaveAttachment: { position in
                                        if let item = message.attachments.first(where: { $0.position == position }), let ref = model.ref(item) { model.save([ref]) }
                                    },
                                    images: thumbImages,
                                    onFailure: { webFailure = $0 })
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.R.panel, style: .continuous))
                        .padding(12)
                }
            } else {
                readingBody
            }
        }
        .modifier(TranslationRunner(text: message.readingText, html: message.originalHTML))
        .task(id: "\(folderID)-\(summary.uid)-\(AttachmentPrefs.shared.style.rawValue)") {
            await model.loadThumbnails(folderID: folderID, uid: summary.uid, attachments: message.attachments)
        }

    }

    /// Message du dossier Brouillons : on le reprend dans le panneau d'écriture (maquette `redaction_outils.html`, 4).
    private var draftBanner: some View {
        let when = Date(timeIntervalSince1970: TimeInterval(message.headers.sentAt ?? summary.sentAt))
        let look = ColorPrefs.shared.style(.interface).tile(Theme.orange)
        return HStack(spacing: 10) {
            Image(systemName: "pencil.line").font(Theme.font(12)).foregroundStyle(look.ink)
                .frame(width: 26, height: 26).rounded(look.fill, radius: Theme.R.tile).accessibilityHidden(true)
            Text(L("draft.banner", when.formatted(date: Calendar.current.isDateInToday(when) ? .omitted : .abbreviated, time: .shortened)))
                .font(Theme.font(12.5)).foregroundStyle(Theme.text).lineLimit(1)
            Spacer(minLength: 8)
            Button(L("draft.continue")) { model.continueDraft() }.buttonStyle(FlatButtonStyle(kind: .primary, compact: true))
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        // Fond neutre : un aplat orange pâle tire au brun sur le thème sombre (Socle : aucun sombre brun).
        .rounded(Theme.floatingControl, radius: Theme.R.row)
        .padding(.horizontal, 12).padding(.top, 12)
    }

    // MARK: En-tête

    @AppStorage("reader.details") private var details = false

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(subject).font(Theme.font(18, .bold)).foregroundStyle(Theme.textStrong).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                controls(pickerAbove: false)
                controls(pickerAbove: true)
                VStack(alignment: .leading, spacing: 0) {
                    senderLine(picker: false).padding(.top, 8)
                    detailLines
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) { answerButtons }
                        HStack(spacing: 8) { toolButtons; Spacer(minLength: 8); modePicker }
                    }
                    .padding(.top, 12)
                }
            }
            ConversationList(current: summary.uid).padding(.top, 10)
            MailBanner(message: message).id(summary.uid)
            FilterNotice()
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 14)
        .frame(maxWidth: centered ? LayoutPrefs.readerColumn : .infinity, alignment: .leading)
        .frame(maxWidth: .infinity)
    }

    /// Lecture/Original au bout de la barre d'actions, ou sur la ligne de l'expéditeur quand la barre manque de place.
    private func controls(pickerAbove: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            senderLine(picker: pickerAbove).padding(.top, 8)
            detailLines
            HStack(spacing: 8) {
                answerButtons; toolSeparator; toolButtons
                if !pickerAbove { Spacer(minLength: 8); modePicker }
            }
            .padding(.top, 12)
        }
    }

    @ViewBuilder private var detailLines: some View {
        if details {
            VStack(alignment: .leading, spacing: 4) {
                if let from = message.headers.from { addressLine(L("reader.from"), [from]) }
                if !message.headers.to.isEmpty { addressLine(L("reader.to"), message.headers.to) }
                if !message.headers.cc.isEmpty { addressLine(L("reader.cc"), message.headers.cc) }
                if model.unified != nil, let account = model.account {
                    Text(L("reader.receivedOn", account.label)).font(Theme.font(11)).foregroundStyle(Theme.textMuted)
                }
                Text(dateText).font(Theme.font(11)).foregroundStyle(Theme.textSubtle)
            }
            .padding(.top, 8).padding(.leading, 30)
        }
    }

    /// Avatar, nom de l'expéditeur et destinataires en bref ; la flèche déplie les adresses et la date complète.
    private func senderLine(picker: Bool) -> some View {
        let from = message.headers.from
        let name = from.map { $0.name ?? $0.email } ?? ""
        return HStack(spacing: 8) {
            Avatar(name: name, email: from?.email ?? "", size: 22)
            Button { withAnimation(.easeOut(duration: 0.15)) { details.toggle() } } label: {
                HStack(spacing: 6) {
                    Text(clipped(name, 36)).font(Theme.font(12.5, .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                    Text(clipped(recipientsText, 34)).font(Theme.font(12)).foregroundStyle(Theme.textMuted).lineLimit(1)
                    Image(systemName: "chevron.down").font(Theme.font(9, .semibold)).foregroundStyle(Theme.textMuted)
                        .rotationEffect(.degrees(details ? 180 : 0)).accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L(details ? "reader.details.hide" : "reader.details.show"))
            .accessibilityLabel(L(details ? "reader.details.hide" : "reader.details.show"))
            Spacer(minLength: 8)
            if !details {
                Text(shortDate).font(Theme.font(11)).foregroundStyle(Theme.textSubtle).lineLimit(1).fixedSize()
                    .help(dateText)
            }
            if picker { modePicker }
        }
    }

    /// Borne la largeur idéale de la ligne : `ViewThatFits` mesure le texte entier.
    private func clipped(_ text: String, _ limit: Int) -> String {
        text.count > limit ? String(text.prefix(limit - 1)) + "…" : text
    }

    /// « à moi », « à Alice +2 ».
    private var recipientsText: String {
        let all = message.headers.to + message.headers.cc
        guard let first = all.first else { return "" }
        let own = model.ownAddresses
        let mine = all.first { own.contains($0.email.lowercased()) }
        let shown = mine ?? first
        let who = mine != nil ? L("reader.toMe") : L("reader.toName", shown.name ?? shown.email)
        return all.count > 1 ? who + " " + L("reader.toMore", all.count - 1) : who
    }

    private var answerButtons: some View {
        HStack(spacing: 8) {
            Button { model.answer(.reply) } label: { Label(L("compose.reply"), systemImage: "arrowshape.turn.up.left") }
                .buttonStyle(FlatButtonStyle(kind: .primary, compact: true)).fixedSize()
            Button(L("compose.replyAll")) { model.answer(.replyAll) }.buttonStyle(FlatButtonStyle(compact: true)).fixedSize()
            Button(L("compose.forward")) { model.answer(.forward) }.buttonStyle(FlatButtonStyle(compact: true)).fixedSize()
        }
        .disabled(!model.canAnswer)
    }

    private var toolSeparator: some View {
        Rectangle().fill(Theme.separator).frame(width: 1, height: 18).padding(.horizontal, 2).accessibilityHidden(true)
    }

    private var toolButtons: some View {
        HStack(spacing: 6) {
            LaterButtons(iconOnly: true)
            InsightButtons(iconOnly: true)
            attachmentsButton
            Button { model.exporting = true } label: { Label(L("pdf.menu"), systemImage: "arrow.down.doc") }
                .buttonStyle(FlatButtonStyle(compact: true, iconOnly: true)).hoverHint(L("pdf.menu") + "  ⇧⌘E")
                .accessibilityLabel(L("pdf.menu"))
        }
    }

    /// Dans la barre d'actions, pour les messages qui ont des pièces jointes : un fichier s'enregistre d'un clic, plusieurs par un menu.
    @ViewBuilder private var attachmentsButton: some View {
        let files = message.attachments
        if files.count == 1, let item = files.first {
            Button { if let ref = model.ref(item) { model.save([ref]) } } label: { Label(L("att.save"), systemImage: "paperclip") }
                .buttonStyle(FlatButtonStyle(compact: true, iconOnly: true))
                .hoverHint(L("att.save") + " · " + item.filename)
                .accessibilityLabel(L("att.save") + " " + item.filename)
        } else if files.count > 1 {
            Menu {
                ForEach(files, id: \.position) { item in
                    Button("\(item.filename) · \(fileSize(item.size))") { if let ref = model.ref(item) { model.save([ref]) } }
                }
                Divider()
                Button(L("att.saveAll")) { model.save(files.compactMap { model.ref($0) }) }
            } label: { Label(L("att.saveAll"), systemImage: "paperclip") }
                .menuStyle(.button).buttonStyle(FlatButtonStyle(compact: true, iconOnly: true))
                .menuIndicator(.hidden).fixedSize()
                .hoverHint(L("att.saveAll"))
                .accessibilityLabel(L("att.saveAll"))
        }
    }

    private var modePicker: some View {
        Segmented(
            options: [AppModel.ReaderMode.reading, .original], selection: model.readerMode,
            label: { $0 == .reading ? L("reader.mode.reading") : L("reader.mode.original") },
            onSelect: { model.readerMode = $0 })
            .fixedSize()
    }

    private var shortDate: String {
        let epoch = message.headers.sentAt ?? summary.sentAt
        return Date(timeIntervalSince1970: TimeInterval(epoch)).formatted(date: .abbreviated, time: .shortened)
    }

    private var subject: String {
        message.headers.subject.isEmpty ? L("reader.noSubject") : message.headers.subject
    }

    private var dateText: String {
        let epoch = message.headers.sentAt ?? summary.sentAt
        return Date(timeIntervalSince1970: TimeInterval(epoch)).formatted(date: .complete, time: .shortened)
    }

    private func addressLine(_ label: String, _ addresses: [MailAddress]) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(label).foregroundStyle(Theme.textMuted).lineLimit(1).frame(width: 38, alignment: .leading)
            Text(addresses.map { address in address.name.map { "\($0) <\(address.email)>" } ?? address.email }.joined(separator: ", "))
                .foregroundStyle(Theme.text).textSelection(.enabled).lineLimit(3)
        }
        .font(Theme.font(12))
    }

    // MARK: Mode lecture

    private var folderID: Int64 { summary.folderID ?? model.messageFolderID ?? 0 }

    private var thumbs: [Int: AttachmentThumb] {
        model.attachmentThumbs[AppModel.thumbKey(folderID: folderID, uid: summary.uid)] ?? [:]
    }

    private var thumbImages: [String: Data] {
        let key = AppModel.thumbKey(folderID: folderID, uid: summary.uid)
        return Dictionary(uniqueKeysWithValues: thumbs.map { (AttachmentPreviewHTML.imageHost(key, $0.key), $0.value.png) })
    }

    private var previewItems: [AttachmentPreviewStack.Item] {
        message.attachments.compactMap { item in
            thumbs[item.position].map { thumb in
                AttachmentPreviewStack.Item(id: "\(item.position)", name: item.filename, thumb: thumb,
                                            onOpen: { model.previewAttachment(position: item.position, in: message.attachments) })
            }
        }
    }

    private var shownText: String {
        if case .done(let translated) = model.translation { return translated }
        return message.readingText.isEmpty ? L("reader.noText") : message.readingText
    }

    private var readingBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                InsightCards()
                ReadingText(text: shownText, color: message.readingText.isEmpty ? Theme.textSubtle : Theme.text,
                            onQuote: quoting ? { model.quoteExcerpt($0) } : nil)
                    .frame(maxWidth: centered ? LayoutPrefs.readerColumn - 48 : 600, alignment: .leading)
                if !previewItems.isEmpty, AttachmentPrefs.shared.style != .none {
                    AttachmentPreviewStack(items: previewItems, style: AttachmentPrefs.shared.style)
                        .frame(maxWidth: centered ? LayoutPrefs.readerColumn - 48 : 600)
                }
                if !message.attachments.isEmpty { AttachmentList(attachments: message.attachments) }
                if !message.links.isEmpty { links }
            }
            .padding(24)
            .frame(maxWidth: centered ? LayoutPrefs.readerColumn : .infinity, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private var links: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("reader.links")).font(Theme.font(11, .bold)).foregroundStyle(Theme.textMuted)
            ForEach(Array(message.links.enumerated()), id: \.offset) { _, link in
                if model.linksDisabled { DisabledLink(url: link.url) } else { Button {
                    if let url = URL(string: link.url) { NSWorkspace.shared.open(url) }
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        if !link.label.isEmpty, link.label != link.url {
                            Text(link.label).font(Theme.font(13)).foregroundStyle(Theme.text).lineLimit(1)
                        }
                        // L'adresse réelle est toujours visible : jamais un texte qui en cache une autre.
                        Text(link.url).font(Theme.font(12)).foregroundStyle(Theme.accent).lineLimit(2).truncationMode(.middle)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
                    .rounded(Theme.control, radius: Theme.R.row)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                }
            }
        }
    }
}

/// « Reporter » et « Me le rappeler » (maquette `maquettes/idees.html`, écran C).
private struct LaterButtons: View {
    @Environment(AppModel.self) private var model
    var iconOnly = false

    var body: some View {
        HStack(spacing: iconOnly ? 6 : 8) {
            Menu { LabelItems() } label: {
                if let label = model.selectedLabel {
                    Label { Text(LabelNames.name(label)) } icon: {
                        Image(systemName: "flag.fill").foregroundStyle(ColorStyle.soft.tile(LabelLook.color(label)).ink)
                    }
                } else {
                    Label(L("label.menu"), systemImage: "flag")
                }
            }
            .menuStyle(.button).buttonStyle(FlatButtonStyle(compact: true, iconOnly: iconOnly))
            .menuIndicator(iconOnly ? .hidden : .visible).fixedSize()
            .modifier(OptionalHint(text: iconOnly ? (model.selectedLabel.map { LabelNames.name($0) } ?? L("label.menu")) : nil))
            menu(L("later.snooze"), "moon.zzz") { SnoozeItems() }
            menu(L("later.remind"), "bell") { FollowUpItems() }
        }
    }

    private func menu<Items: View>(_ title: String, _ symbol: String, @ViewBuilder items: () -> Items) -> some View {
        Menu(content: items) { Label(title, systemImage: symbol) }
            .menuStyle(.button).buttonStyle(FlatButtonStyle(compact: true, iconOnly: iconOnly))
            .menuIndicator(iconOnly ? .hidden : .visible).fixedSize()
            .modifier(OptionalHint(text: iconOnly ? title : nil))
    }
}

/// Étiquettes, échéance et « Fait » : communs au bouton du lecteur, au menu « Message » et à la palette.
struct LabelItems: View {
    let model: AppModel?
    @Environment(AppModel.self) private var shared: AppModel?

    init(model: AppModel? = nil) { self.model = model }

    var body: some View {
        if let model = model ?? shared {
            ForEach(FlagLabel.allCases, id: \.self) { label in
                Button {
                    model.labelSelected(model.selectedLabel == label ? nil : label)
                } label: {
                    Label(LabelNames.name(label), systemImage: model.selectedLabel == label ? "checkmark" : "flag.fill")
                }
                .keyboardShortcut(KeyEquivalent(Character("\(label.rawValue)")), modifiers: [.command, .option])
            }
            Divider()
            Menu(L("label.due")) {
                ForEach(MailStore.dueChoices(now: Date(), calendar: .current), id: \.key) { choice in
                    Button(L("label.due.\(choice.key)") + " · " + choice.date.formatted(.dateTime.weekday(.abbreviated).day().month())) {
                        model.setDueSelected(choice.date)
                    }
                }
                Divider()
                Button(L("label.due.none")) { model.setDueSelected(nil) }
            }
            Button(L("label.done")) { model.doneSelected() }
                .disabled(model.selectedLabel == nil && !model.hasBulk)
            Button(L("label.remove")) { model.labelSelected(nil) }.disabled(model.selectedLabel == nil && !model.hasBulk)
            Divider()
            SettingsLink { Text(L("label.rename")) }
        }
    }
}

/// Les échéances proposées, communes au bouton et au menu « Message ».
struct SnoozeItems: View {
    let model: AppModel?
    @Environment(AppModel.self) private var shared: AppModel?

    init(model: AppModel? = nil) { self.model = model }

    var body: some View {
        if let model = model ?? shared {
            ForEach(model.snoozeChoices, id: \.date) { choice in
                Button(L("outbox.preset.\(choice.preset)") + " · " + choice.date.formatted(.dateTime.weekday(.abbreviated).hour().minute())) {
                    model.snoozeSelected(until: choice.date)
                }
            }
            Button(L("outbox.preset.custom")) { model.pickingSnooze = true }
            if model.selectedIsSnoozed {
                Divider()
                Button(L("later.unsnooze")) { model.unsnoozeSelected() }
            }
        }
    }
}

struct FollowUpItems: View {
    let model: AppModel?
    @Environment(AppModel.self) private var shared: AppModel?

    init(model: AppModel? = nil) { self.model = model }

    var body: some View {
        if let model = model ?? shared {
            ForEach([2, 7], id: \.self) { days in
                Button(L("later.followUp.in", days)) { model.followUpSelected(days: days) }
            }
            if model.selectedNeedsFollowUp {
                Divider()
                Button(L("later.followUp.done")) { model.cancelFollowUpSelected() }
            }
        }
    }
}

/// Les autres messages de la conversation, repliés (maquette `maquettes/idees.html`, écran A).
private struct ConversationList: View {
    @Environment(AppModel.self) private var model
    let current: UInt32
    @State private var expanded: Set<String> = []

    private var others: [ThreadMessage] {
        model.conversation.filter { !($0.folderID == model.messageFolderID && $0.uid == current) }
    }

    var body: some View {
        if !others.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(L("thread.count", model.conversation.count)).font(Theme.font(11)).foregroundStyle(Theme.textMuted)
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(others) { one in row(one) }
                    }
                }
                .frame(maxHeight: 190)
                .fixedSize(horizontal: false, vertical: others.count <= 4 && expanded.isEmpty)
                .defaultScrollAnchor(.bottom)
            }
            .padding(.bottom, 10)
        }
    }

    private func row(_ one: ThreadMessage) -> some View {
        let open = expanded.contains(one.id)
        let name = one.folderRole == "sent" ? L("thread.you") : one.fromName ?? one.fromEmail ?? L("list.unknownSender")
        let text = model.conversationTexts[one.id]
        let first = text?.split(separator: "\n").first.map(String.init) ?? ""
        return Button {
            if open { expanded.remove(one.id) } else {
                expanded.insert(one.id)
                Task { await model.loadText(one) }
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(open || first.isEmpty ? name : name + " · " + first).lineLimit(1)
                        .font(Theme.font(12, open ? .semibold : .regular))
                    Spacer(minLength: 8)
                    Text(Date(timeIntervalSince1970: TimeInterval(one.sentAt)).formatted(date: .abbreviated, time: .omitted))
                        .font(Theme.font(11))
                }
                if open {
                    Text(text ?? L("reader.loading")).font(Theme.font(12.5)).foregroundStyle(Theme.text)
                        .lineLimit(40).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .foregroundStyle(open ? Theme.textStrong : Theme.textMuted)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .overlay(RoundedRectangle(cornerRadius: Theme.R.row, style: .continuous).strokeBorder(Theme.separator, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(L("thread.expand"))
    }
}
