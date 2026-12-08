import MAiLSCore
import SwiftUI

extension AttachmentKind {
    var symbol: String {
        switch self {
        case .image: "photo"
        case .pdf: "doc.richtext"
        case .document: "doc.text"
        case .sheet: "tablecells"
        case .archive: "doc.zipper"
        case .code: "terminal"
        case .other: "paperclip"
        }
    }

    var color: Color {
        switch self {
        case .image: Theme.blue
        case .pdf: Theme.red
        case .document: Theme.indigo
        case .sheet: Theme.green
        case .archive: Theme.cyan
        case .code: Theme.orange
        case .other: Theme.indigo
        }
    }
}

func fileSize(_ bytes: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }

/// Sous le texte d'un message.
struct AttachmentList: View {
    @Environment(AppModel.self) private var model
    let attachments: [AttachmentInfo]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L("reader.attachments")).font(Theme.font(11, .bold)).foregroundStyle(Theme.textMuted)
                Spacer()
                if attachments.count > 1 {
                    Button(L("att.saveAll")) { model.save(attachments.compactMap { model.ref($0) }) }
                        .buttonStyle(FlatButtonStyle(compact: true))
                }
            }
            ForEach(attachments, id: \.position) { item in
                let kind = AttachmentKind(filename: item.filename)
                HStack(spacing: 10) {
                    Tile(symbol: kind.symbol, color: kind.color)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.filename).font(Theme.font(13)).foregroundStyle(Theme.text).lineLimit(1).truncationMode(.middle)
                        Text(fileSize(item.size)).font(Theme.font(11)).foregroundStyle(Theme.textMuted)
                    }
                    Spacer(minLength: 8)
                    if kind.canRunCode {
                        Pill(text: L("att.code"), color: Theme.warning)
                    } else {
                        Button(L("att.preview")) { if let ref = model.ref(item) { model.preview(ref) } }
                            .buttonStyle(FlatButtonStyle(compact: true))
                    }
                    Button(L("att.save")) { if let ref = model.ref(item) { model.save([ref]) } }
                        .buttonStyle(FlatButtonStyle(compact: true))
                }
                .padding(.leading, 10).padding(.trailing, 8)
                .frame(minHeight: 46)
                .rounded(Theme.control, radius: Theme.R.row)
            }
        }
    }
}

/// Au-dessus de l'affichage original : une pastille par fichier (aperçu au clic, enregistrement à côté).
struct AttachmentStrip: View {
    @Environment(AppModel.self) private var model
    let attachments: [AttachmentInfo]

    var body: some View {
        WrapLayout(spacing: 8, centered: true) {
            ForEach(attachments, id: \.position) { item in chip(item) }
            if attachments.count > 1 {
                Button(L("att.saveAll")) { model.save(attachments.compactMap { model.ref($0) }) }
                    .buttonStyle(FlatButtonStyle(compact: true)).fixedSize()
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func chip(_ item: AttachmentInfo) -> some View {
        let kind = AttachmentKind(filename: item.filename)
        return HStack(spacing: 8) {
            Button { if !kind.canRunCode, let ref = model.ref(item) { model.preview(ref) } } label: {
                HStack(spacing: 8) {
                    // Bleu de la ligne choisie de la colonne de gauche (maquette `apercu_pj.html`).
                    Image(systemName: kind.symbol).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(AttachmentChipLook.ink)
                        .frame(width: 20, height: 20)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(AttachmentChipLook.tile))
                    Text(item.filename).font(Theme.font(12.5)).foregroundStyle(Theme.text)
                        .lineLimit(1).truncationMode(.middle).frame(maxWidth: 260, alignment: .leading).fixedSize()
                    Text(fileSize(item.size)).font(Theme.font(11)).foregroundStyle(Theme.text.opacity(0.75)).fixedSize()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(kind.canRunCode)
            .hoverHint(kind.canRunCode ? L("att.code") : L("att.preview"))
            Button { if let ref = model.ref(item) { model.save([ref]) } } label: {
                Image(systemName: "arrow.down.circle").font(Theme.font(13)).foregroundStyle(Theme.text.opacity(0.75))
            }
            .buttonStyle(.plain)
            .hoverHint(L("att.save"))
            .accessibilityLabel(L("att.save"))
        }
        .padding(.leading, 6).padding(.trailing, 10)
        .frame(height: 32)
        .rounded(AttachmentChipLook.fill, radius: Theme.R.row)
    }
}

/// La boîte « Pièces jointes » : tous les comptes.
struct AttachmentsBox: View {
    @Environment(AppModel.self) private var model
    @State private var selected: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(L("att.box")).font(Theme.font(19, .bold)).foregroundStyle(Theme.textStrong)
                Text(model.attachmentTotal > model.attachmentEntries.count
                     ? L("att.count.partial", model.attachmentEntries.count, model.attachmentTotal)
                     : L("att.count", model.attachmentTotal))
                    .font(Theme.font(12)).foregroundStyle(Theme.textMuted)
                Spacer()
                Segmented(options: AttachmentGroup.allCases, selection: model.attachmentGroup,
                          label: { L("att.group.\($0)") }, onSelect: { model.attachmentGroup = $0; model.reloadAttachments() })
            }
            if model.attachmentEntries.isEmpty {
                Text(L("att.empty")).font(Theme.font(13)).foregroundStyle(Theme.textSubtle)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.attachmentEntries) { entry in row(entry) }
                    }
                }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .surface(Theme.card, radius: Theme.R.panel)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        // Barre d'espace : aperçu, comme dans le Finder.
        .onKeyPress(.space) {
            guard let entry = model.attachmentEntries.first(where: { $0.id == selected }) else { return .ignored }
            model.preview(ref(entry))
            return .handled
        }
    }

    private func ref(_ entry: AttachmentEntry) -> AppModel.AttachmentRef {
        AppModel.AttachmentRef(folderID: entry.folderID, uid: entry.uid, position: entry.position, name: entry.name)
    }

    private func row(_ entry: AttachmentEntry) -> some View {
        let on = entry.id == selected
        let date = Date(timeIntervalSince1970: TimeInterval(entry.sentAt)).formatted(date: .abbreviated, time: .omitted)
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                Tile(symbol: entry.kind.symbol, color: entry.kind.color)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.name).font(Theme.font(13)).foregroundStyle(Theme.text).lineLimit(1).truncationMode(.middle)
                    Text([entry.fromName ?? entry.fromEmail ?? "", entry.subject, fileSize(entry.size), date]
                        .filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(Theme.font(11)).foregroundStyle(Theme.textMuted).lineLimit(1)
                }
                Spacer(minLength: 8)
                if on {
                    if entry.kind.canRunCode {
                        Pill(text: L("att.code"), color: Theme.warning)
                    } else {
                        Button(L("att.preview")) { model.preview(ref(entry)) }.buttonStyle(FlatButtonStyle(compact: true))
                    }
                    Button(L("att.save")) { model.save([ref(entry)]) }.buttonStyle(FlatButtonStyle(compact: true))
                    Button(L("att.show")) { Task { await model.showMessage(folderID: entry.folderID, uid: entry.uid) } }
                        .buttonStyle(FlatButtonStyle(compact: true))
                }
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 50)
            .rounded(on ? Theme.selected : .clear, radius: Theme.R.row)
            .contentShape(Rectangle())
            .onTapGesture { selected = entry.id; focused = true }
            Rectangle().fill(Theme.separator).frame(height: 0.5)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(on ? .isSelected : .isButton)
        .accessibilityAction { selected = entry.id }
    }
}
