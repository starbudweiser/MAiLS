import MAiLSCore
import SwiftUI

/// Mode Signatures de la fenêtre principale (maquette `maquettes/signatures.html`).
struct SignaturesView: View {
    @Environment(AppModel.self) private var app
    private var model: SignaturesModel { app.signatures }

    var body: some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: Theme.M.margin) {
                SignatureSidebar().frame(width: 260)
                VStack(spacing: Theme.M.margin) {
                    toolbar
                    if model.panel != .content, model.draft != nil {
                        SignatureGallery(design: model.panel == .design)
                    } else if model.draft != nil {
                        HStack(spacing: Theme.M.margin) {
                            SignatureEditor().frame(width: 380)
                            preview
                        }
                    } else {
                        empty
                    }
                }
            }
            .padding(Theme.M.margin)
            sheets
        }
        .task { await model.load() }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            if let draft = model.draft {
                HStack(spacing: 10) {
                    Tile(symbol: "signature", color: Theme.blue, size: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(draft.name).font(Theme.font(13, .semibold)).foregroundStyle(Theme.textStrong).lineLimit(1)
                        Text(draft.isDefault ? L("sig.usedByDefault") : draft.content.recipe.layout.title)
                            .font(Theme.font(11)).foregroundStyle(Theme.textMuted).lineLimit(1)
                    }
                }
                .padding(.leading, 8).padding(.trailing, 16)
                .frame(height: Theme.M.toolbarHeight)
                .surface(Theme.panel, radius: Theme.R.capsule)
            }
            WindowDragArea()
            Segmented(options: SignaturesModel.Panel.allCases, selection: model.panel, label: { L("sig.tab.\($0)") }) { model.panel = $0 }
            // En icône seule : la barre doit laisser lire le nom de la signature.
            Button { model.sheet = .learn } label: { Image(systemName: "sparkles") }
                .buttonStyle(FlatButtonStyle()).fixedSize().disabled(model.draft == nil)
                .help(L("sig.learn")).accessibilityLabel(L("sig.learn"))
            Button { model.sheet = .sources } label: { Label(L("sig.reuse"), systemImage: "square.and.arrow.down") }
                .buttonStyle(FlatButtonStyle()).fixedSize()
            Button { app.closeSignatures() } label: {
                HStack(spacing: 6) {
                    Text(L("sig.close"))
                    Text("esc").font(Theme.font(11)).opacity(0.75)
                }
            }
            .buttonStyle(FlatButtonStyle(kind: .primary)).fixedSize()
            // Échap ferme d'abord la feuille ouverte, puis le module.
            .keyboardShortcut(model.sheet == nil && model.deleteRequest == nil ? .cancelAction : nil)
        }
        .frame(height: Theme.M.toolbarHeight)
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("sig.preview.click")).font(Theme.font(11, .semibold)).foregroundStyle(Theme.textMuted).padding(.bottom, 8)
            SignatureWebView(html: "<p style=\"font:13px -apple-system;color:#555;margin:0 0 18px\">\(L("sig.preview.letter"))</p>"
                + model.preview + "<!--\(model.replay)-->", zoom: 0.85, onElement: { model.choose($0) })
                .clipShape(RoundedRectangle(cornerRadius: Theme.R.row, style: .continuous))
            HStack(spacing: 8) {
                Text(model.message ?? L("sig.preview.note")).font(Theme.font(11)).foregroundStyle(Theme.textMuted).lineLimit(2)
                Spacer(minLength: 0)
                Button(L("sig.export")) { model.message = nil; model.sheet = .export }
                    .buttonStyle(FlatButtonStyle()).disabled(model.rendered == nil)
                Button(L("sig.copy")) { model.copy() }.buttonStyle(FlatButtonStyle()).disabled(model.rendered == nil)
                Button(L("sig.save")) { Task { await model.save() } }
                    .buttonStyle(FlatButtonStyle(kind: .primary)).disabled(!model.isDirty).keyboardShortcut("s")
            }
            .padding(.top, 12)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .surface(Theme.card, radius: Theme.R.panel)
    }

    private var empty: some View {
        VStack(spacing: 12) {
            Text(L("sig.empty")).font(Theme.font(13)).foregroundStyle(Theme.textMuted).multilineTextAlignment(.center)
            HStack(spacing: 8) {
                Button(L("sig.new")) { model.create() }.buttonStyle(FlatButtonStyle(kind: .primary))
                Button(L("sig.reuse")) { model.sheet = .sources }.buttonStyle(FlatButtonStyle())
            }
            if let message = model.message { Text(message).font(Theme.font(12)).foregroundStyle(Theme.textMuted) }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .surface(Theme.card, radius: Theme.R.panel)
    }

    @ViewBuilder private var sheets: some View {
        switch model.sheet {
        case .crop: CropSheet()
        case .learn: LearnSheet()
        case .sources: SourcesSheet()
        case .review: ReviewSheet()
        case .export: ExportSheet()
        case nil: EmptyView()
        }
        if let signature = model.deleteRequest {
            ConfirmDialog(
                title: L("sig.delete.title"), message: L("sig.delete.message", signature.name), confirm: L("sig.delete"), cancel: L("remove.cancel"),
                onConfirm: { model.delete(signature); model.deleteRequest = nil },
                onCancel: { model.deleteRequest = nil })
        }
    }
}

private struct SignatureSidebar: View {
    @Environment(AppModel.self) private var app
    @State private var renaming: Int64?
    @State private var name = ""
    @FocusState private var nameFocused: Bool
    private var model: SignaturesModel { app.signatures }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WindowDragArea().frame(height: Theme.M.topRow)
            Text(L("sig.title")).font(Theme.font(15, .bold)).foregroundStyle(Theme.textStrong).padding(.horizontal, 20).padding(.bottom, 6)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(model.signatures) { row($0) }
                    if !model.recipes.isEmpty {
                        Text(L("sig.learned")).font(Theme.font(11, .semibold)).foregroundStyle(Theme.textMuted)
                            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 5)
                        ForEach(model.recipes) { recipe in
                            Button { model.apply(recipe.recipe) } label: {
                                line(symbol: "sparkles", color: Theme.orange, title: recipe.name, subtitle: L("sig.learned.from.\(recipe.source)"), selected: false)
                            }
                            .buttonStyle(.plain)
                            .contextMenu { Button(L("sig.delete"), role: .destructive) { model.delete(recipe) } }
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                Button { model.create() } label: {
                    Label(L("sig.new"), systemImage: "plus").font(Theme.font(13)).foregroundStyle(Theme.textStrong)
                        .frame(maxWidth: .infinity).frame(height: 34)
                        .rounded(Theme.control, radius: Theme.R.button).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                IconButton(symbol: "square.and.arrow.down", label: L("sig.reuse"), size: 34, fill: Theme.control, stroked: false) { model.sheet = .sources }
            }
            .padding(.horizontal, 10).padding(.vertical, 10)
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .surface(Theme.panel, radius: Theme.R.panel)
    }

    @ViewBuilder private func row(_ signature: MailSignature) -> some View {
        let selected = model.draft?.id == signature.id
        if renaming == signature.id {
            TextField("", text: $name)
                .modifier(CapsuleField(height: 34, focused: true))
                .focused($nameFocused)
                .onSubmit { model.rename(signature.id, to: name); renaming = nil }
                .onExitCommand { renaming = nil }
                .padding(.horizontal, 10).padding(.vertical, 5)
        } else {
            Button { model.select(signature) } label: {
                line(symbol: "signature", color: Theme.palette[Int(signature.id % Int64(Theme.palette.count))], title: signature.name,
                     subtitle: signature.content.recipe.layout.title + (signature.isDefault ? " · " + L("sig.default") : ""), selected: selected)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .contextMenu {
                Button(L("sig.rename")) { name = signature.name; renaming = signature.id; nameFocused = true }
                Button(L("sig.makeDefault")) { model.makeDefault(signature.id) }.disabled(signature.isDefault)
                Button(L("sig.duplicate")) { model.create(signature.content, name: L("sig.copyOf", signature.name)) }
                Divider()
                Button(L("sig.delete"), role: .destructive) { model.deleteRequest = signature }
            }
        }
    }

    private func line(symbol: String, color: Color, title: String, subtitle: String, selected: Bool) -> some View {
        HStack(spacing: 10) {
            Tile(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(Theme.font(13, selected ? .semibold : .regular)).foregroundStyle(Theme.textStrong).lineLimit(1)
                Text(subtitle).font(Theme.font(11)).foregroundStyle(Theme.textMuted).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(height: Theme.M.doubleRow)
        .rounded(selected ? Theme.selected : .clear, radius: Theme.R.row)
        .padding(.horizontal, 10)
        .contentShape(Rectangle())
    }
}

/// Panneaux « Classic » et « Design » : les modèles, avec les informations de la signature en cours.
private struct SignatureGallery: View {
    @Environment(AppModel.self) private var app
    let design: Bool
    private var model: SignaturesModel { app.signatures }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 8) {
                ForEach(design ? SignatureLayout.designs : SignatureLayout.classics, id: \.self) { layout in
                    let recipe = model.recipe(for: layout)
                    GalleryCard(title: layout.title, subtitle: layout.subtitle, recipe: recipe,
                                selected: model.draft?.content.recipe.layout == layout
                                    && !model.recipes.contains { $0.recipe == model.draft?.content.recipe })
                }
                ForEach(model.recipes.filter { $0.recipe.layout.isDesign == design }) { learned in
                    GalleryCard(title: learned.name, subtitle: L("sig.learned.badge"), recipe: learned.recipe,
                                selected: model.draft?.content.recipe == learned.recipe)
                }
                if !design {
                    Button { model.sheet = .learn } label: {
                        VStack(spacing: 10) {
                            Image(systemName: "sparkles")
                            Text(L("sig.learn")).font(Theme.font(12))
                        }
                        .foregroundStyle(Theme.textMuted)
                        .frame(maxWidth: .infinity).frame(height: 236)
                        .surface(Theme.card, radius: Theme.R.panel).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .id(design)
    }
}

private struct GalleryCard: View {
    @Environment(AppModel.self) private var app
    let title: String
    let subtitle: String
    let recipe: StyleRecipe
    let selected: Bool
    @State private var html = ""
    @State private var width: CGFloat = 440

    var body: some View {
        Button { app.signatures.apply(recipe) } label: {
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    Text(title).font(Theme.font(12, .semibold)).foregroundStyle(Theme.textStrong)
                    if recipe.layout.canAnimate {
                        Text(L("sig.anim.badge")).font(Theme.font(10, .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 7).padding(.vertical, 2).rounded(Theme.accent, radius: Theme.R.button)
                    }
                    Spacer()
                    Text(subtitle).font(Theme.font(12)).foregroundStyle(Theme.textMuted)
                }
                .lineLimit(1)
                SignatureWebView(html: html, zoom: min(recipe.layout.isDesign ? 0.66 : 0.7, (width - 24) / 560), centered: true)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.R.button, style: .continuous))
            }
            .padding(10)
            .frame(height: 236)
            .surface(Theme.card, radius: Theme.R.panel)
            .overlay(RoundedRectangle(cornerRadius: Theme.R.panel, style: .continuous).strokeBorder(selected ? Theme.accent : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .task(id: "\(recipe)\(app.signatures.draft?.content.profile.name ?? "")") { html = await app.signatures.thumbnail(of: recipe) }
    }
}
