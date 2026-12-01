import AppKit
import MAiLSCore
import SwiftUI

extension PhishingReason {
    var text: String {
        let key = "reason.\(code.rawValue)"
        switch values.count {
        case 0: return L(key)
        case 1: return L(key, values[0])
        default: return L(key, values[0], values[1])
        }
    }
}

/// Sous l'en-tête d'un message : alerte d'hameçonnage avec ses raisons, ou actions sur une publicité.
struct FilterNotice: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let detail = model.filterDetail {
            switch detail.verdict {
            case .suspect: phishing(detail)
            case .ad: advertising
            case .normal: EmptyView()
            }
        }
    }

    private func phishing(_ detail: FilterDetail) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
                Text(L("filter.alert.title"))
            }
            .font(Theme.font(13, .bold))
            .foregroundStyle(Theme.danger)
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(detail.reasons.sorted { $0.points > $1.points }.prefix(5).enumerated()), id: \.offset) { _, reason in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("•").accessibilityHidden(true)
                        Text(reason.text).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    }
                }
            }
            .font(Theme.font(12))
            .foregroundStyle(Theme.text)
            .padding(.leading, 8)
            HStack(spacing: 8) {
                Button(L("filter.alert.block")) { model.blockAndJunk() }.buttonStyle(FlatButtonStyle(kind: .destructive, compact: true))
                Button(L("filter.alert.legit")) { model.judge(.normal) }.buttonStyle(FlatButtonStyle(compact: true))
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.R.row, style: .continuous).fill(Theme.destructiveFill.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: Theme.R.row, style: .continuous).strokeBorder(Theme.destructiveFill.opacity(0.45), lineWidth: 1))
        .padding(.top, 12)
        .accessibilityElement(children: .contain)
    }

    private var advertising: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { advertisingButtons }
            VStack(alignment: .leading, spacing: 8) { advertisingButtons }
        }
        .padding(.top, 12)
    }

    @ViewBuilder private var advertisingButtons: some View {
        if let url = model.unsubscribeURL {
            Button(L("filter.unsubscribe")) { NSWorkspace.shared.open(url) }.buttonStyle(FlatButtonStyle(compact: true)).help(url.absoluteString)
        }
        if model.senderToBlock != nil {
            Button { model.requestBlock() } label: { Label(L("filter.block.sender"), systemImage: "nosign") }.buttonStyle(FlatButtonStyle(compact: true))
        }
        Button(L("filter.notAd")) { model.judge(.normal) }.buttonStyle(FlatButtonStyle(compact: true))
    }
}

/// Adresse d'un message suspect : montrée, jamais cliquable.
struct DisabledLink: View {
    let url: String

    var body: some View {
        HStack(spacing: 8) {
            Text(url).strikethrough().font(Theme.font(12)).foregroundStyle(Theme.textMuted).lineLimit(2).truncationMode(.middle)
                .textSelection(.enabled)
            Spacer(minLength: 8)
            Text(L("filter.linkDisabled")).font(Theme.font(11)).foregroundStyle(Theme.textMuted).fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
        .rounded(Theme.control, radius: Theme.R.row)
    }
}

/// Case à cocher du Flat Round.
struct CheckMark: View {
    let on: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(on ? Theme.accent : Theme.floatingControl)
            .frame(width: 16, height: 16)
            .overlay { if on { Image(systemName: "checkmark").font(Theme.font(10, .bold)).foregroundStyle(.white) } }
            .accessibilityHidden(true)
    }
}

/// Voile et feuille flottante centrée.
struct SheetOverlay<Content: View>: View {
    var width: CGFloat
    let onCancel: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            Theme.scrim.contentShape(Rectangle()).onTapGesture(perform: onCancel)
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, 24)
                .padding(.top, 24)
                .padding(.bottom, 20)
                .frame(width: width, alignment: .leading)
                .floatingSurface()
        }
        .accessibilityAddTraits(.isModal)
    }
}

/// « Bloquer cet expéditeur » : l'adresse ou le domaine, la destination, et les messages déjà reçus.
struct BlockSheet: View {
    @Environment(AppModel.self) private var model
    let request: BlockRequest
    @State private var wholeDomain = false
    @State private var action: BlockAction?
    @State private var includeExisting = true
    @State private var existing = 0

    private var domainPattern: String? {
        MailDomain.ofAddress(request.address).flatMap { BlockedSender.normalize("@" + $0) }
    }
    private var pattern: String { wholeDomain ? (domainPattern ?? request.address) : request.address }
    private var chosenAction: BlockAction { action ?? model.filterSettings.blockedAction }

    var body: some View {
        SheetOverlay(width: 520, onCancel: cancel) {
            Text(L("filter.block.title")).font(Theme.font(19, .bold)).foregroundStyle(Theme.textStrong)
            Text(L("filter.block.explain")).font(Theme.font(12.5)).foregroundStyle(Theme.textMuted)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            if request.isCorrespondent {
                Pill(text: L("filter.block.known"), color: Theme.warning).padding(.top, 10)
            }
            heading(L("filter.block.who"))
            VStack(spacing: 6) {
                radio(false, L("filter.block.address"), request.address)
                if let domain = domainPattern { radio(true, L("filter.block.domain"), domain) }
            }
            heading(L("filter.block.what"))
            Segmented(options: BlockAction.allCases, selection: chosenAction, label: { $0.label }, fill: true, onSelect: { action = $0 })
            if existing > 0 {
                Button { includeExisting.toggle() } label: {
                    HStack(spacing: 10) {
                        CheckMark(on: includeExisting)
                        Text(existing == 1 ? L("filter.block.existingOne") : L("filter.block.existing", existing)).font(Theme.font(12.5)).foregroundStyle(Theme.text)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(includeExisting ? .isSelected : [])
                .padding(.top, 14)
            }
            HStack(spacing: 8) {
                Spacer()
                Button(L("remove.cancel"), action: cancel).buttonStyle(FlatButtonStyle()).keyboardShortcut(.cancelAction)
                Button(L("filter.block.confirm")) {
                    model.block(pattern, name: request.name, action: chosenAction, includingExisting: includeExisting && existing > 0)
                }
                .buttonStyle(FlatButtonStyle(kind: .primary)).keyboardShortcut(.defaultAction)
            }
            .padding(.top, 20)
        }
        // Un correspondant connu : rien d'ancien n'est déplacé sans qu'on le demande.
        .onAppear { includeExisting = !request.isCorrespondent }
        .task(id: pattern) {
            guard let id = model.account?.id else { return }
            existing = (try? await model.store.messagesFrom(pattern, accountID: id))?.values.reduce(0) { $0 + $1.count } ?? 0
        }
    }

    private func cancel() { model.blockRequest = nil }

    private func heading(_ text: String) -> some View {
        Text(text).font(Theme.font(12, .semibold)).foregroundStyle(Theme.textMuted).padding(.top, 14).padding(.bottom, 6)
    }

    private func radio(_ domain: Bool, _ title: String, _ detail: String) -> some View {
        let on = wholeDomain == domain
        return Button { wholeDomain = domain } label: {
            HStack(spacing: 12) {
                Circle().strokeBorder(on ? Theme.accent : Theme.textSubtle, lineWidth: on ? 5 : 1.5).frame(width: 16, height: 16)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(Theme.font(13)).foregroundStyle(Theme.text)
                    Text(detail).font(Theme.font(11)).foregroundStyle(Theme.textMuted).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .rounded(Theme.floatingControl, radius: Theme.R.row)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

extension BlockAction {
    var label: String { self == .junk ? L("folder.junk") : L("folder.trash") }
}
