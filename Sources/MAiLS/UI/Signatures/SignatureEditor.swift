import AppKit
import MAiLSCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Colonne de saisie : Identité, Réseaux, Photo, Bannière, Style.
struct SignatureEditor: View {
    @Environment(AppModel.self) private var app
    @State private var photoItem: PhotosPickerItem?
    private var model: SignaturesModel { app.signatures }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Segmented(options: SignaturesModel.Tab.allCases, selection: model.tab,
                      label: { L("sig.tab.\($0)") }, fill: true) { model.tab = $0 }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    switch model.tab {
                    case .identity: identity
                    case .networks: networks
                    case .photo: photo
                    case .banner: banner
                    case .style: style
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(2)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxHeight: .infinity, alignment: .top)
        .surface(Theme.card, radius: Theme.R.panel)
    }

    private func bind<T>(_ path: WritableKeyPath<MailSignature.Content, T>, _ fallback: T) -> Binding<T> {
        Binding(get: { model.draft?.content[keyPath: path] ?? fallback },
                set: { model.draft?.content[keyPath: path] = $0 })
    }

    private func field(_ key: String, _ path: WritableKeyPath<MailSignature.Content, String>) -> LabeledField {
        LabeledField(label: L(key), text: bind(path, ""))
    }

    // MARK: Identité

    @ViewBuilder private var identity: some View {
        FieldLabel(L("sig.group.identity"))
        Grid(horizontalSpacing: 8, verticalSpacing: 6) {
            GridRow { field("sig.field.name", \.profile.name); field("sig.field.jobTitle", \.profile.jobTitle) }
            GridRow { field("sig.field.company", \.profile.company); field("sig.field.department", \.profile.department) }
        }
        FieldLabel(L("sig.group.contact"))
        Grid(horizontalSpacing: 8, verticalSpacing: 6) {
            GridRow { field("sig.field.phone", \.profile.phone); field("sig.field.mobile", \.profile.mobile) }
            field("sig.field.email", \.profile.email)
            GridRow { field("sig.field.website", \.profile.website); field("sig.field.booking", \.profile.booking) }
            field("sig.field.address", \.profile.address)
        }
        FieldLabel(L("sig.group.legal"))
        TextField(L("sig.legal.placeholder"), text: bind(\.profile.legal, ""), axis: .vertical)
            .textFieldStyle(.plain).font(Theme.font(12.5)).foregroundStyle(Theme.textStrong).lineLimit(1...4)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .rounded(Theme.control, radius: Theme.R.capsule)
    }

    // MARK: Réseaux

    private var links: [SocialLink] { model.draft?.content.profile.networks ?? [] }

    @ViewBuilder private var networks: some View {
        FieldLabel(L("sig.networks.yours"))
        if links.isEmpty { Text(L("sig.networks.none")).font(Theme.font(12)).foregroundStyle(Theme.textMuted) }
        ForEach(links) { link in
            HStack(spacing: 10) {
                Image(systemName: "line.3.horizontal").font(Theme.font(11)).foregroundStyle(Theme.textSubtle)
                    .draggable(link.network.rawValue).help(L("sig.networks.drag"))
                NetworkIcon(network: link.network, color: link.network.brandColor)
                TextField(link.network.title, text: urlBinding(link.network))
                    .modifier(CapsuleField(height: 30, focused: false))
                    .accessibilityLabel(link.network.title)
                Button { toggle(link.network) } label: { Image(systemName: "xmark").foregroundStyle(Theme.textMuted).frame(width: 24, height: 24) }
                    .buttonStyle(.plain).accessibilityLabel(L("sig.networks.remove", link.network.title))
            }
            .padding(.bottom, 6)
            .dropDestination(for: String.self) { items, _ in move(items.first, before: link.network) }
        }
        FieldLabel(L("sig.networks.add"))
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            ForEach(SocialNetwork.allCases) { network in
                let on = links.contains { $0.network == network }
                Button { toggle(network) } label: {
                    choice(NetworkIcon(network: network, color: network.brandColor, size: 28), network.title, on: on)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        FieldLabel(L("sig.networks.style"))
        iconStyles
        Text(L("sig.networks.hint")).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted).padding(.top, 10)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var iconStyles: some View {
        let accent = model.draft?.content.recipe.accent ?? "#12355b"
        return HStack(spacing: 8) {
            ForEach(IconStyle.allCases, id: \.self) { style in
                let on = model.draft?.content.recipe.iconStyle == style
                Button { model.draft?.content.recipe.iconStyle = style } label: {
                    VStack(spacing: 5) {
                        NetworkIcon(network: .linkedin, color: accent, size: 28, style: style)
                        Text(L("sig.iconStyle.\(style.rawValue)")).font(Theme.font(10)).foregroundStyle(Color(signatureHex: "#555555")).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                    .rounded(.white, radius: Theme.R.row)
                    .overlay(RoundedRectangle(cornerRadius: Theme.R.row).strokeBorder(on ? Theme.accent : Theme.separator, lineWidth: on ? 2 : 0.5))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private func choice(_ icon: NetworkIcon, _ title: String, on: Bool) -> some View {
        VStack(spacing: 4) {
            icon
            Text(title).font(Theme.font(10)).foregroundStyle(on ? Theme.textStrong : Theme.textMuted).lineLimit(1)
        }
        .frame(maxWidth: .infinity).padding(.top, 8).padding(.bottom, 6)
        .rounded(Theme.control, radius: Theme.R.row)
        .overlay(RoundedRectangle(cornerRadius: Theme.R.row).strokeBorder(on ? Theme.accent : .clear, lineWidth: 2))
        .contentShape(Rectangle())
    }

    private func urlBinding(_ network: SocialNetwork) -> Binding<String> {
        Binding(get: { links.first { $0.network == network }?.url ?? "" }, set: { value in
            guard let index = links.firstIndex(where: { $0.network == network }) else { return }
            model.draft?.content.profile.networks[index].url = value
        })
    }

    private func toggle(_ network: SocialNetwork) {
        if links.contains(where: { $0.network == network }) { model.draft?.content.profile.networks.removeAll { $0.network == network } }
        else { model.draft?.content.profile.networks.append(SocialLink(network: network)) }
    }

    private func move(_ raw: String?, before target: SocialNetwork) -> Bool {
        var list = links
        guard let raw, let moved = SocialNetwork(rawValue: raw), moved != target,
              let from = list.firstIndex(where: { $0.network == moved }), let to = list.firstIndex(where: { $0.network == target }) else { return false }
        list.insert(list.remove(at: from), at: to)
        model.draft?.content.profile.networks = list
        return true
    }

    // MARK: Photo et logo

    @ViewBuilder private var photo: some View {
        FieldLabel(L("sig.group.photo"))
        if let data = model.photoData, let content = model.draft?.content {
            let portrait = content.crop.shape == .portrait
            if let png = SignatureImages.photo(data, crop: content.crop, width: portrait ? 112 : 120, height: portrait ? 146 : 120, ringColor: content.recipe.accent),
               let image = NSImage(data: png) {
                Image(nsImage: image).resizable().frame(width: portrait ? 112 : 120, height: portrait ? 146 : 120)
                    .accessibilityLabel(L("sig.group.photo"))
            }
            HStack(spacing: 8) {
                Button(L("sig.photo.crop")) { model.sheet = .crop }.buttonStyle(FlatButtonStyle())
                Button(L("sig.photo.remove")) { model.removePhoto() }.buttonStyle(FlatButtonStyle())
            }
            .padding(.top, 10)
        } else {
            Text(L("sig.photo.drop")).font(Theme.font(12)).foregroundStyle(Theme.textMuted)
                .frame(maxWidth: .infinity).frame(height: 120)
                .overlay(RoundedRectangle(cornerRadius: Theme.R.row).strokeBorder(Theme.textSubtle, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        }
        HStack(spacing: 8) {
            Button(L("sig.photo.file")) { pickImage { model.setPhoto($0) } }.buttonStyle(FlatButtonStyle())
            PhotosPicker(L("sig.photo.library"), selection: $photoItem, matching: .images).buttonStyle(FlatButtonStyle())
        }
        .padding(.top, 8)
        .onChange(of: photoItem) {
            guard let item = photoItem else { return }
            photoItem = nil
            Task { if let data = try? await item.loadTransferable(type: Data.self) { model.setPhoto(data) } }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, let data = try? Data(contentsOf: url) else { return false }
            model.setPhoto(data)
            return true
        }
        if model.draft?.content.recipe.layout.usesPhoto == false {
            Text(L("sig.photo.unused")).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted).padding(.top, 6)
        }
        FieldLabel(L("sig.group.logo"))
        HStack(spacing: 8) {
            if let data = model.logoData, let image = NSImage(data: data) {
                Image(nsImage: image).resizable().scaledToFit().frame(width: 44, height: 44).accessibilityLabel(L("sig.group.logo"))
            }
            Button(L("sig.logo.file")) { pickImage { model.setLogo($0) } }.buttonStyle(FlatButtonStyle())
            if model.logoData != nil { Button(L("sig.photo.remove")) { model.setLogo(nil) }.buttonStyle(FlatButtonStyle()) }
        }
        Text(L("sig.logo.hint")).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted).padding(.top, 6)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func pickImage(_ use: (Data) -> Void) {
        guard let url = chooseSignatureFile([.image], message: L("sig.photo.panel")), let data = try? Data(contentsOf: url) else { return }
        use(data)
    }

    // MARK: Bannière

    @ViewBuilder private var banner: some View {
        FieldLabel(L("sig.group.banner"))
        Toggle(L("sig.banner.enable"), isOn: bind(\.profile.banner.enabled, false))
            .toggleStyle(.switch).font(Theme.font(12.5))
        VStack(spacing: 6) {
            field("sig.banner.title", \.profile.banner.title)
            field("sig.banner.subtitle", \.profile.banner.subtitle)
            field("sig.banner.button", \.profile.banner.button)
            field("sig.banner.url", \.profile.banner.url)
        }
        .padding(.top, 8)
        ColorPicker(L("sig.banner.color"), selection: Binding(
            get: { Color(signatureHex: model.draft.map { $0.content.profile.banner.background.isEmpty ? $0.content.recipe.accent : $0.content.profile.banner.background } ?? "#12355b") },
            set: { model.draft?.content.profile.banner.background = $0.signatureHex }), supportsOpacity: false)
            .font(Theme.font(12.5)).padding(.top, 10)
        if model.draft?.content.recipe.layout.usesBanner == false {
            Text(L("sig.banner.unused")).font(Theme.font(11.5)).foregroundStyle(Theme.textMuted).padding(.top, 8)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Style

    @ViewBuilder private var style: some View {
        FieldLabel(L("sig.style.color"))
        HStack(spacing: 8) {
            ForEach(StyleRecipe.accents, id: \.self) { hex in
                let on = model.draft?.content.recipe.accent == hex
                Button { model.draft?.content.recipe.accent = hex } label: {
                    Circle().fill(Color(signatureHex: hex)).frame(width: 22, height: 22)
                        .overlay(Circle().strokeBorder(Theme.textSubtle, lineWidth: 1))
                        .padding(3)
                        .overlay(Circle().strokeBorder(on ? Theme.accent : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain).accessibilityLabel(hex).accessibilityAddTraits(on ? .isSelected : [])
            }
            ColorPicker("", selection: Binding(get: { Color(signatureHex: model.draft?.content.recipe.accent ?? "#12355b") },
                                               set: { model.draft?.content.recipe.accent = $0.signatureHex }), supportsOpacity: false)
                .labelsHidden().accessibilityLabel(L("sig.style.color"))
        }
        FieldLabel(L("sig.style.font"))
        Segmented(options: [true, false], selection: model.draft?.content.recipe.serif ?? false,
                  label: { $0 ? L("sig.style.serif") : L("sig.style.sans") }, fill: true) { model.draft?.content.recipe.serif = $0 }
        FieldLabel(L("sig.networks.style"))
        iconStyles
        FieldLabel(L("sig.style.layout"))
        HStack {
            Text(model.draft?.content.recipe.layout.title ?? "").font(Theme.font(12.5)).foregroundStyle(Theme.textStrong)
            Spacer()
            Button(L("sig.style.choose")) { model.showGallery = true }.buttonStyle(FlatButtonStyle(compact: true))
        }
    }
}

/// Icône d'un réseau telle qu'elle sera envoyée.
struct NetworkIcon: View {
    let network: SocialNetwork
    let color: String
    var size = 26
    var style: IconStyle = .round

    var body: some View {
        let icon: SignatureIcon = switch style {
        case .round, .brand: SignatureIcon(glyph: network.rawValue, size: size, color: "#ffffff", background: style == .brand ? network.brandColor : color)
        case .rounded: SignatureIcon(glyph: network.rawValue, size: size, color: "#ffffff", background: color, radius: 6)
        case .outline: SignatureIcon(glyph: network.rawValue, size: size, color: color, background: "#ffffff", border: color)
        case .glyph: SignatureIcon(glyph: network.rawValue, size: size - 6, color: color)
        }
        if let image = NSImage(data: Data(icon.svg(pixels: size * 3).utf8)) {
            Image(nsImage: image).resizable().frame(width: CGFloat(icon.size), height: CGFloat(icon.size))
                .frame(width: CGFloat(size), height: CGFloat(size))
                .accessibilityHidden(true)
        }
    }
}
