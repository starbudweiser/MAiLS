import AppKit
import MAiLSCore
import Observation

/// État de la fenêtre Signatures : liste, signature en cours, aperçu, feuilles ouvertes.
@MainActor
@Observable
final class SignaturesModel {
    enum Tab: Int, CaseIterable { case identity, networks, photo, banner, style }
    enum Sheet: Equatable { case crop, learn, sources, review, export }
    enum Panel: CaseIterable { case content, classic, design }

    let store: MailStore
    private let folder: URL

    var signatures: [MailSignature] = []
    var recipes: [LearnedRecipe] = []
    /// La signature en cours de modification.
    var draft: MailSignature? { didSet { if draft?.content != oldValue?.content || draft?.id != oldValue?.id { scheduleRender() } } }
    var tab = Tab.identity { didSet { if tab != oldValue { scheduleRender() } } }
    /// Contenu de la signature, ou l'une des deux galeries de modèles.
    var panel = Panel.content
    /// L'élément réglé dans l'onglet Style.
    var element = SignatureRenderer.Element.name { didSet { if element != oldValue { scheduleRender() } } }
    /// L'aperçu cliquable ; `rendered` reste la version à copier.
    var preview = ""
    /// Change pour relancer l'animation de l'aperçu.
    private(set) var replay = 0
    /// Montre ce que voient les messageries qui n'affichent que la première image.
    var stillPreview = false { didSet { if stillPreview != oldValue { scheduleRender() } } }
    var sheet: Sheet?
    var rendered: RenderedSignature?
    var message: String?
    var deleteRequest: MailSignature?
    /// Signatures trouvées par la reprise, en attente de vérification.
    var found: [(signature: ExtractedSignature, count: Int)] = []
    private(set) var photoData: Data?
    private(set) var logoData: Data?
    private var renderTask: Task<Void, Never>?

    init(store: MailStore, folder: URL) {
        self.store = store
        self.folder = folder.appendingPathComponent("Signatures", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
    }

    var isDirty: Bool {
        guard let draft, let saved = signatures.first(where: { $0.id == draft.id }) else { return false }
        return saved != draft
    }

    func load() async {
        do {
            signatures = try await store.signatures()
            recipes = try await store.learnedRecipes()
        } catch {
            message = error.localizedDescription
        }
        if draft == nil, let first = signatures.first(where: \.isDefault) ?? signatures.first { show(first) }
    }

    func select(_ signature: MailSignature) {
        Task {
            if isDirty { await save() }
            show(signatures.first { $0.id == signature.id } ?? signature)
        }
    }

    private func show(_ signature: MailSignature) {
        panel = .content
        stillPreview = false
        photoData = read(signature.content.photoFile)
        logoData = read(signature.content.logoFile)
        draft = signature
        scheduleRender()
    }

    func create(_ content: MailSignature.Content? = nil, name: String? = nil) {
        Task {
            if isDirty { await save() }
            var start = content ?? MailSignature.Content()
            if content == nil, let current = draft?.content {
                start = current  // une nouvelle signature repart des mêmes informations
            }
            let signature = MailSignature(name: name ?? L("sig.defaultName", signatures.count + 1), content: start)
            do {
                let id = try await store.save(signature)
                signatures = try await store.signatures()
                if let saved = signatures.first(where: { $0.id == id }) { show(saved) }
            } catch {
                message = error.localizedDescription
            }
        }
    }

    func save() async {
        guard let draft else { return }
        do {
            try await store.save(draft)
            signatures = try await store.signatures()
            if let saved = signatures.first(where: { $0.id == self.draft?.id }) { self.draft = saved }
        } catch {
            message = error.localizedDescription
        }
    }

    func rename(_ id: Int64, to name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, var signature = signatures.first(where: { $0.id == id }) else { return }
        signature.name = clean
        Task {
            _ = try? await store.save(signature)
            signatures = (try? await store.signatures()) ?? signatures
            if draft?.id == id { draft?.name = clean }
        }
    }

    func makeDefault(_ id: Int64) {
        Task {
            try? await store.setDefaultSignature(id)
            signatures = (try? await store.signatures()) ?? signatures
            draft?.isDefault = draft?.id == id
        }
    }

    func delete(_ signature: MailSignature) {
        Task {
            try? await store.deleteSignature(signature.id)
            signatures = (try? await store.signatures()) ?? []
            if draft?.id == signature.id {
                draft = nil
                rendered = nil
                if let next = signatures.first { show(next) }
            }
        }
    }

    func apply(_ recipe: StyleRecipe) {
        if draft == nil { return }
        if draft?.content.recipe.layout != recipe.layout { draft?.content.crop.shape = recipe.layout.defaultShape }
        draft?.content.recipe = recipe
        panel = .content
        tab = .photo
    }

    /// La recette d'un modèle proposé ; les dix premiers gardent la couleur choisie.
    func recipe(for layout: SignatureLayout) -> StyleRecipe {
        var recipe = StyleRecipe(layout: layout)
        if layout.keepsAccent, let current = draft?.content.recipe, current.layout.keepsAccent { recipe.accent = current.accent }
        return recipe
    }

    /// Clic dans l'aperçu : on ouvre les réglages de l'élément.
    func choose(_ chosen: SignatureRenderer.Element) {
        panel = .content
        if chosen == .photo {
            tab = .photo
        } else {
            element = chosen
            tab = .style
        }
    }

    func replayAnimation() {
        stillPreview = false
        replay += 1
    }

    func revertToModel() {
        guard let layout = draft?.content.recipe.layout else { return }
        draft?.content.recipe = StyleRecipe(layout: layout)
        draft?.content.crop.shape = layout.defaultShape
    }

    func saveAsModel() {
        guard let recipe = draft?.content.recipe else { return }
        let count = recipes.filter { $0.source == "custom" }.count
        let learned = LearnedRecipe(name: "\(recipe.layout.title) \(count + 1)", source: "custom", recipe: recipe)
        Task {
            try? await store.add(learned)
            recipes = (try? await store.learnedRecipes()) ?? recipes
            message = L("sig.model.saved", learned.name)
        }
    }

    func add(_ learned: LearnedRecipe) {
        Task {
            try? await store.add(learned)
            recipes = (try? await store.learnedRecipes()) ?? recipes
            apply(learned.recipe)
            panel = learned.recipe.layout.isDesign ? .design : .classic
        }
    }

    func delete(_ recipe: LearnedRecipe) {
        Task {
            try? await store.deleteRecipe(recipe.id)
            recipes = (try? await store.learnedRecipes()) ?? []
        }
    }

    // MARK: Images (copies dans le dossier de données ; les originaux ne sont jamais modifiés)

    private func read(_ file: String?) -> Data? {
        file.flatMap { try? Data(contentsOf: folder.appendingPathComponent($0)) }
    }

    private func keep(_ data: Data) -> String? {
        guard data.count < 40_000_000, SignatureImages.load(data, maxPixels: 64) != nil else {
            message = L("sig.image.unreadable")
            return nil
        }
        let name = UUID().uuidString + ".img"
        do {
            try data.write(to: folder.appendingPathComponent(name), options: .atomic)
            return name
        } catch {
            message = error.localizedDescription
            return nil
        }
    }

    func setPhoto(_ data: Data) {
        guard draft != nil, let name = keep(data) else { return }
        photoData = data
        var crop = PhotoCrop()
        crop.shape = draft?.content.recipe.layout.defaultShape ?? .round
        draft?.content.crop = SignatureImages.centeredOnFace(data, crop: crop) ?? crop
        draft?.content.photoFile = name
        sheet = .crop
    }

    func removePhoto() {
        photoData = nil
        draft?.content.photoFile = nil
        scheduleRender()
    }

    func setLogo(_ data: Data?) {
        if let data {
            guard let name = keep(data) else { return }
            logoData = data
            draft?.content.logoFile = name
        } else {
            logoData = nil
            draft?.content.logoFile = nil
        }
    }

    // MARK: Aperçu

    private func scheduleRender() {
        renderTask?.cancel()
        guard let content = draft?.content else { return }
        let assets = SignatureRenderer.Assets(photo: photoData, logo: logoData)
        var still = content
        if stillPreview { still.recipe.animated = false }
        let shown = still
        let selected: SignatureRenderer.Element? = tab == .photo ? .photo : (tab == .style ? element : nil)
        renderTask = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let out = await Task.detached(priority: .userInitiated) {
                (SignatureRenderer.render(content, assets: assets),
                 SignatureRenderer.render(shown, assets: assets, marks: true, selected: selected).selfContainedHTML)
            }.value
            guard !Task.isCancelled else { return }
            rendered = out.0
            preview = out.1
        }
    }

    /// Rendu pour la galerie : les informations de la signature en cours, sinon un exemple fictif.
    func thumbnail(of recipe: StyleRecipe) async -> String {
        var content = draft?.content ?? MailSignature.Content()
        content.recipe = recipe
        if content.profile.isEmpty { content.profile = Self.sample }
        var photo = photoData
        if photo == nil, recipe.layout.usesPhoto {
            photo = SignatureImages.monogram(content.profile.name, side: 140, color: "#8a8f98")
            content.crop = PhotoCrop()
            content.crop.shape = recipe.layout.defaultShape
        }
        if recipe.layout != draft?.content.recipe.layout { content.crop.shape = recipe.layout.defaultShape }
        let assets = SignatureRenderer.Assets(photo: photo, logo: logoData)
        let final = content
        return await Task.detached(priority: .utility) { SignatureRenderer.render(final, assets: assets).selfContainedHTML }.value
    }

    private static var sample: SignatureProfile {
        var p = SignatureProfile()
        p.name = "Camille Moreau"
        p.jobTitle = L("sig.sample.job")
        p.company = "Atelier Nord"
        p.mobile = "+33 6 00 00 00 00"
        p.email = "camille@atelier-nord.example"
        p.website = "atelier-nord.example"
        p.networks = [.linkedin, .instagram, .x].map { SocialLink(network: $0, url: "example.com") }
        p.address = L("sig.sample.address")
        p.banner.enabled = true
        p.banner.title = L("sig.sample.bannerTitle")
        p.banner.subtitle = L("sig.sample.bannerSubtitle")
        p.banner.button = L("sig.sample.bannerButton")
        return p
    }

    func copy() {
        guard let rendered else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(rendered.selfContainedHTML, forType: .html)
        pasteboard.setString(rendered.text, forType: .string)
        message = L("sig.copied")
    }

    // MARK: Reprise

    func review(_ results: [(signature: ExtractedSignature, count: Int)]) {
        if results.isEmpty {
            message = L("sig.sources.nothing")
        } else {
            found = results
            sheet = .review
        }
    }

    func createFromReview(_ signature: ExtractedSignature, keeping fields: Set<ExtractedSignature.Field>) {
        var content = draft?.content ?? MailSignature.Content()
        signature.apply(to: &content.profile, keeping: fields)
        sheet = nil
        create(content)
    }
}
