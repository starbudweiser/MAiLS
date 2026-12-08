import MAiLSCore
import SwiftUI

/// Bandeau sous l'en-tête : lettre d'information, publicité, pisteurs et images bloquées (maquette `maquettes/desabo.html`).
struct MailBanner: View {
    @Environment(AppModel.self) private var model
    let message: ReadableMessage
    @State private var showTrackers = false

    private var isAd: Bool { model.filterDetail?.verdict == .ad }
    private var hasActions: Bool { model.unsubscribeMethod != nil || model.unsubscribeRefused || isAd }
    private var hasPills: Bool { message.blockedRemoteCount > 0 || message.trackingPixelCount > 0 || message.truncated }

    var body: some View {
        if hasActions || hasPills || model.labelSuggestion != nil {
            VStack(alignment: .trailing, spacing: 6) {
                WrapLayout(spacing: 8) {
                    if hasActions { actions }
                    if hasPills { pills }
                    if let label = model.labelSuggestion { suggestion(label) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10).padding(.vertical, 8)
                .rounded(Theme.sunken, radius: Theme.R.row)
                if showTrackers, !message.trackers.isEmpty { trackerList }
            }
            .padding(.top, 10)
        }
    }

    /// « Facture détectée : la marquer « À payer » ? » Ne s'applique jamais sans un clic.
    private func suggestion(_ label: FlagLabel) -> some View {
        HStack(spacing: 8) {
            if hasActions || hasPills {
                Rectangle().fill(Theme.separator).frame(width: 1, height: 16).accessibilityHidden(true)
            }
            Image(systemName: "sparkle").foregroundStyle(Theme.textMuted).accessibilityHidden(true)
            let text = L(label == .pay ? "label.suggest.pay" : "label.suggest.reply", LabelNames.name(label))
            Text(text).font(Theme.font(12)).foregroundStyle(Theme.text).lineLimit(1).help(text)
            Button(L("label.suggest.yes")) { model.labelSelected(label) }.buttonStyle(FlatButtonStyle(compact: true)).fixedSize()
        }
    }

    @ViewBuilder private var actions: some View {
        if model.unsubscribeRefused {
            Pill(text: L("unsub.refused"), color: Theme.warning)
        } else if let method = model.unsubscribeMethod {
            if let date = model.unsubscribedDate {
                Pill(text: L("unsub.done", date.formatted(date: .abbreviated, time: .omitted)), color: Theme.green)
            } else if case .failed(let detail) = model.unsubscribeState {
                Pill(text: L("unsub.failed", detail), color: Theme.warning).help(detail)
                Button(L("unsub.retry")) { model.unsubscribe() }.buttonStyle(FlatButtonStyle(compact: true))
            } else {
                Text(L("unsub.newsletter")).font(Theme.font(12)).foregroundStyle(Theme.text).fixedSize()
                unsubscribeButton(method)
            }
        }
        if (model.unsubscribeMethod != nil || isAd) && !model.isSuspectOpen {
            if model.senderToBlock != nil {
                Button(L("filter.block.sender")) { model.requestBlock() }.buttonStyle(FlatButtonStyle(compact: true))
            }
            if isAd { Button(L("filter.notAd")) { model.judge(.normal) }.buttonStyle(FlatButtonStyle(compact: true)) }
        }
    }

    @ViewBuilder private func unsubscribeButton(_ method: Unsubscribe.Method) -> some View {
        switch method {
        case .oneClick(let url):
            Button(model.unsubscribeState == .sending ? L("unsub.sending") : L("filter.unsubscribe")) { model.unsubscribe() }
                .buttonStyle(FlatButtonStyle(kind: .primary, compact: true))
                .disabled(model.unsubscribeState == .sending)
                .help(url.host() ?? "")
        case .page(let url):
            Button(L("unsub.page")) { model.unsubscribe() }.buttonStyle(FlatButtonStyle(compact: true)).help(url.absoluteString)
        case .mail(let link):
            Button(L("unsub.mail")) { model.unsubscribe() }.buttonStyle(FlatButtonStyle(compact: true))
                .disabled(!model.canCompose).help(link.to.joined(separator: ", "))
        }
    }

    @ViewBuilder private var pills: some View {
        if message.trackingPixelCount > 0 {
            Button { showTrackers.toggle() } label: {
                Pill(text: L("reader.trackers", message.trackingPixelCount), color: Theme.warning)
            }
            .buttonStyle(.plain)
            .disabled(message.trackers.isEmpty)
        }
        if message.blockedRemoteCount > 0 {
            // Un clic télécharge les images ; l'expéditeur peut alors savoir que le message a été ouvert.
            Button { model.showRemoteImages() } label: {
                Pill(text: model.loadingRemoteImages ? L("reader.images.loading") : L("reader.blocked", message.blockedRemoteCount),
                     color: Theme.warning)
            }
            .buttonStyle(.plain)
            .disabled(message.remoteImages.isEmpty || model.loadingRemoteImages)
            .help(L("reader.images.help"))
            .accessibilityHint(L("reader.images.help"))
        }
        if message.truncated { Pill(text: L("reader.truncated"), color: Theme.warning) }
    }

    private var trackerList: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("trackers.title")).font(Theme.font(12, .bold)).foregroundStyle(Theme.textStrong).padding(.bottom, 6)
            ForEach(message.trackers) { tracker in
                Rectangle().fill(Theme.separator).frame(height: 0.5)
                HStack(spacing: 10) {
                    Text(tracker.host).foregroundStyle(Theme.text).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    Spacer(minLength: 8)
                    Text(L(tracker.hidden ? "trackers.hidden" : "trackers.tiny")).foregroundStyle(Theme.textMuted)
                }
                .font(Theme.font(12))
                .padding(.vertical, 5)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(width: 360)
        .rounded(Theme.floating, radius: Theme.R.capsule)
        .overlay(RoundedRectangle(cornerRadius: Theme.R.capsule, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
    }
}

/// Range ses éléments en ligne et passe à la suivante quand la largeur manque.
struct WrapLayout: Layout {
    var spacing: CGFloat
    /// Chaque ligne centrée dans la largeur offerte.
    var centered = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = arrange(subviews, width: proposal.width ?? .infinity)
        if centered, let width = proposal.width, width.isFinite { return CGSize(width: width, height: frames.map(\.maxY).max() ?? 0) }
        return CGSize(width: frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, arrange(subviews, width: bounds.width)) {
            // Centré dans sa ligne : un texte plus bas qu'un bouton reste aligné avec lui.
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.midY), anchor: .leading,
                       proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [CGRect] {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 0, start = 0
        func closeLine() {
            for index in start..<frames.count { frames[index].origin.y = y + (height - frames[index].height) / 2 }
            y += height + spacing
            start = frames.count
        }
        for view in subviews {
            var size = view.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if x > 0, x + size.width > width {
                closeLine()
                x = 0
                height = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            height = max(height, size.height)
            x += size.width + spacing
        }
        closeLine()
        if centered, width.isFinite {
            // Décale chaque ligne de la moitié de la place qui lui reste.
            var index = 0
            while index < frames.count {
                var end = index + 1
                while end < frames.count, frames[end].minX > frames[end - 1].minX { end += 1 }  // une ligne : x croissant
                let shift = max(0, (width - frames[end - 1].maxX) / 2)
                for k in index..<end { frames[k].origin.x += shift }
                index = end
            }
        }
        return frames
    }
}

/// Rien ne part sans cette confirmation.
struct UnsubscribeSheet: View {
    @Environment(AppModel.self) private var model
    let request: AppModel.UnsubscribeRequest

    var body: some View {
        ZStack {
            Theme.scrim.contentShape(Rectangle()).onTapGesture { model.confirmingUnsubscribe = nil }
            VStack(alignment: .leading, spacing: 3) {
                Text(L("unsub.ask.title", request.name)).font(Theme.font(15, .bold)).foregroundStyle(Theme.textStrong)
                Text(L("unsub.ask.message", request.url.host() ?? "")).font(Theme.font(12)).foregroundStyle(Theme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Spacer()
                    Button(L("remove.cancel")) { model.confirmingUnsubscribe = nil }
                        .buttonStyle(FlatButtonStyle()).keyboardShortcut(.cancelAction)
                    Button(L("filter.unsubscribe")) { model.confirmUnsubscribe() }
                        .buttonStyle(FlatButtonStyle(kind: .primary)).keyboardShortcut(.defaultAction)
                }
                .padding(.top, 11)
            }
            .padding(.horizontal, 20).padding(.vertical, 18)
            .frame(width: 420)
            .floatingSurface()
        }
        .accessibilityAddTraits(.isModal)
    }
}
