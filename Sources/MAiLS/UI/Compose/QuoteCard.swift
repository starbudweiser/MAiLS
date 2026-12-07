import MAiLSCore
import SwiftUI

/// Message cité dans le panneau d'écriture (maquette `maquettes/citation.html`) : carte repliée (A), citation en relief (B),
/// ou liste des passages à citer (C). Toujours sous la signature ; une croix le retire de la réponse.
struct QuoteCard: View {
    @Environment(AppModel.self) private var model
    let quote: QuotedMessage
    @State private var open = ComposeDefaults.quoteStyle == .shown
    @State private var full = false
    @State private var hovered: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if !quote.included {
                excerpts
            } else if open {
                OriginalWebView(html: quote.previewDocument, paper: ColorPrefs.shared.paper.hex)
                    .frame(minHeight: 60, maxHeight: full ? 420 : 190)
                    .background(Color(nsColor: NSColor(hexString: ColorPrefs.shared.paper.hex ?? "#ffffff") ?? .white))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.R.button, style: .continuous))
                Button(full ? L("compose.quote.less") : L("compose.quote.all")) { full.toggle() }
                    .buttonStyle(.plain).font(Theme.font(11.5, .semibold)).foregroundStyle(Theme.quoteBar)
            } else {
                Text(verbatim: quote.text.replacingOccurrences(of: "\n", with: " "))
                    .font(Theme.font(12.5)).foregroundStyle(Theme.textMuted).lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { open = true }
            }
        }
        .padding(.leading, 13).padding([.trailing, .vertical], 10)
        .background(Theme.quoteCard)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.quoteBar).frame(width: 3) }
        .clipShape(RoundedRectangle(cornerRadius: Theme.R.button, style: .continuous))
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(verbatim: String(quote.author.prefix(1)).uppercased())
                .font(Theme.font(9, .bold)).foregroundStyle(Theme.quoteBar)
                .frame(width: 20, height: 20).background(Circle().fill(Theme.control))
                .accessibilityHidden(true)
            Text(quote.included ? L("compose.quote.card", quote.author, quote.date) : L("compose.excerpt.hint", quote.author))
                .font(Theme.font(11.5)).foregroundStyle(Theme.textMuted).lineLimit(1)
            Spacer(minLength: 8)
            if quote.included {
                Button { open.toggle(); full = false } label: {
                    Label(open ? L("compose.quote.fold") : L("compose.quote.unfold"), systemImage: open ? "chevron.up" : "chevron.down")
                        .font(Theme.font(11.5, .semibold))
                }
                .buttonStyle(FlatButtonStyle(compact: true)).fixedSize()
            }
            IconButton(symbol: "xmark", label: L("compose.quote.remove"), size: 26, radius: Theme.R.button, fill: Theme.control) {
                model.compose.draft?.quote = nil
            }
        }
    }

    /// Un clic sur un passage le cite au curseur, avec une ligne pour y répondre.
    private var excerpts: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(quote.paragraphs.enumerated()), id: \.offset) { index, paragraph in
                    Button { model.quoteExcerpt(paragraph) } label: {
                        Text(verbatim: paragraph).font(Theme.font(12.5)).foregroundStyle(Theme.text).lineLimit(3)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: Theme.R.button, style: .continuous)
                                .fill(hovered == index ? Theme.control : .clear))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hovered = $0 ? index : (hovered == index ? nil : hovered) }
                    .help(L("compose.excerpt.cite"))
                }
            }
        }
        .frame(minHeight: 60, maxHeight: 130)
    }
}
