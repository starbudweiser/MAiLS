import Foundation

/// Réseaux proposés dans une signature.
public enum SocialNetwork: String, Codable, Sendable, CaseIterable, Identifiable {
    case linkedin, instagram, x, facebook, youtube, flickr, behance, dribbble, github, tiktok, whatsapp, bluesky, mastodon
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .linkedin: "LinkedIn"
        case .instagram: "Instagram"
        case .x: "X"
        case .facebook: "Facebook"
        case .youtube: "YouTube"
        case .flickr: "Flickr"
        case .behance: "Behance"
        case .dribbble: "Dribbble"
        case .github: "GitHub"
        case .tiktok: "TikTok"
        case .whatsapp: "WhatsApp"
        case .bluesky: "Bluesky"
        case .mastodon: "Mastodon"
        }
    }

    /// Couleur de la marque, pour le style « Marques ».
    public var brandColor: String {
        switch self {
        case .linkedin: "#0a66c2"
        case .instagram: "#d62976"
        case .x, .tiktok: "#111111"
        case .facebook: "#1877f2"
        case .youtube: "#e60023"
        case .flickr: "#0063dc"
        case .github: "#24292f"
        case .behance: "#1769ff"
        case .dribbble: "#ea4c89"
        case .whatsapp: "#128c4a"
        case .bluesky: "#1185fe"
        case .mastodon: "#5b4be1"
        }
    }

    /// Réseau reconnu d'après l'adresse d'un lien.
    public static func detect(_ link: String) -> SocialNetwork? {
        guard let url = URL(string: link.lowercased().hasPrefix("http") ? link.lowercased() : "https://" + link.lowercased()),
              let host = url.host() else { return nil }
        let table: [(String, SocialNetwork)] = [
            ("linkedin.com", .linkedin), ("instagram.com", .instagram), ("x.com", .x), ("twitter.com", .x),
            ("facebook.com", .facebook), ("youtube.com", .youtube), ("flickr.com", .flickr), ("flic.kr", .flickr), ("behance.net", .behance), ("dribbble.com", .dribbble),
            ("github.com", .github), ("tiktok.com", .tiktok), ("wa.me", .whatsapp), ("whatsapp.com", .whatsapp),
            ("bsky.app", .bluesky), ("mastodon.social", .mastodon),
        ]
        return table.first { host == $0.0 || host.hasSuffix("." + $0.0) }?.1
    }
}

public struct SocialLink: Codable, Sendable, Equatable, Identifiable {
    public var network: SocialNetwork
    public var url: String
    public var id: String { network.rawValue }
    public init(network: SocialNetwork, url: String = "") {
        self.network = network
        self.url = url
    }
}

public enum IconStyle: String, Codable, Sendable, CaseIterable {
    case round, rounded, outline, brand, glyph
}

public enum PhotoShape: String, Codable, Sendable, CaseIterable {
    case round, square, rounded, portrait, landscape, arch, hexagon

    /// Largeur divisée par hauteur : la photo est recadrée à ce rapport, jamais étirée.
    public var aspect: Double {
        switch self {
        case .round, .square, .rounded, .hexagon: 1
        case .portrait: 0.8
        case .landscape: 1.5
        case .arch: 0.75
        }
    }
}

/// Cadrage d'une photo. L'original n'est jamais modifié.
public struct PhotoCrop: Codable, Sendable, Equatable {
    /// 1 : le plus grand cadre possible ; 4 : quatre fois plus serré.
    public var zoom = 1.0
    /// Centre du cadre, en fraction de l'image (origine en haut à gauche).
    public var centerX = 0.5
    public var centerY = 0.5
    /// Redressement en degrés (-15 à 15).
    public var angle = 0.0
    public var quarterTurns = 0
    public var monochrome = false
    public var ring = false
    public var shape: PhotoShape = .round
    public init() {}
}

public struct SignatureBanner: Codable, Sendable, Equatable {
    public var enabled = false
    public var title = ""
    public var subtitle = ""
    public var button = ""
    public var url = ""
    public var background = ""
    public init() {}
}

/// Les informations de la personne.
public struct SignatureProfile: Codable, Sendable, Equatable {
    public var name = ""
    public var jobTitle = ""
    public var company = ""
    public var department = ""
    public var phone = ""
    public var mobile = ""
    public var email = ""
    public var website = ""
    public var booking = ""
    public var address = ""
    public var legal = ""
    public var networks: [SocialLink] = []
    public var banner = SignatureBanner()
    public init() {}

    public var isEmpty: Bool { [name, jobTitle, company, phone, mobile, email, website].allSatisfy(\.isEmpty) }
}

public enum SignatureLayout: String, Codable, Sendable, CaseIterable {
    // Classic
    case vitrine, aplat, colonnes, pied, carte, portrait, nuit, manuscrite, campagne, compact
    case partage, etiquettes, filets, rendezvous
    // Design
    case pellicule, viseur, une, billet, clap, planche, instantane, suisse, formes, monogramme, paraphe, console

    public static let classics = Array(allCases.prefix(14))
    public static let designs = Array(allCases.dropFirst(14))
    public var isDesign: Bool { Self.designs.contains(self) }
    /// Les dix premiers modèles gardent la couleur choisie quand on passe de l'un à l'autre.
    public var keepsAccent: Bool { Self.allCases.prefix(10).contains(self) }

    /// Modèles où un seul petit élément peut bouger (GIF joint au message).
    public var canAnimate: Bool { [.pellicule, .viseur, .clap, .planche, .paraphe].contains(self) }

    /// Modèles qui dessinent un cartouche (fond ou bandeau) dont la marge haute et basse se règle.
    public var hasCard: Bool {
        [.aplat, .carte, .nuit, .pied, .vitrine, .campagne, .rendezvous, .filets,
         .pellicule, .billet, .clap, .formes, .monogramme, .console, .suisse].contains(self)
    }

    public var usesPhoto: Bool { self != .colonnes && self != .campagne && self != .compact }
    public var usesLogo: Bool { self == .colonnes || self == .pied || self == .campagne || self == .partage }
    public var usesBanner: Bool { self == .vitrine || self == .campagne || self == .rendezvous }

    /// Forme de photo posée quand on choisit le modèle ; elle reste modifiable.
    public var defaultShape: PhotoShape {
        switch self {
        case .pied, .clap, .filets, .console: .rounded
        case .portrait, .etiquettes, .pellicule, .une, .planche, .suisse: .portrait
        case .viseur, .instantane: .square
        case .formes, .monogramme: .arch
        default: .round
        }
    }

    /// Couleurs propres au modèle : accent, texte, fond.
    public var palette: (accent: String, ink: String, paper: String) {
        switch self {
        case .partage: ("#0f4c81", "#1f2430", "#ffffff")
        case .etiquettes: ("#7a2e4d", "#262626", "#ffffff")
        case .filets: ("#1f6f54", "#222222", "#ffffff")
        case .rendezvous: ("#b4410e", "#222222", "#ffffff")
        case .pellicule: ("#f2b233", "#f4efe4", "#111013")
        case .viseur: ("#e5402f", "#17181a", "#ffffff")
        case .une: ("#c8102e", "#141414", "#ffffff")
        case .billet: ("#d9480f", "#2a2118", "#f6ecd9")
        case .clap: ("#ffd23f", "#ffffff", "#18191c")
        case .planche: ("#e8641a", "#161616", "#ffffff")
        case .instantane: ("#2457c5", "#222222", "#ffffff")
        case .suisse: ("#e2231a", "#111111", "#ffffff")
        case .formes: ("#1d4ed8", "#14213d", "#fbf6ec")
        case .monogramme: ("#a8843f", "#2b2721", "#fffdf8")
        case .paraphe: ("#1f3a5f", "#222222", "#ffffff")
        case .console: ("#3ddc84", "#d7dde5", "#0f1720")
        case .nuit: ("#12355b", "#ffffff", "#14171d")
        default: ("#12355b", "#222222", "#ffffff")
        }
    }
}

/// Mise en forme : les modèles sont des recettes, les modèles appris aussi.
/// Les champs facultatifs sont les réglages posés élément par élément ; vides, le modèle décide.
public struct StyleRecipe: Codable, Sendable, Equatable {
    public var layout: SignatureLayout = .vitrine
    public var accent = "#12355b"
    public var secondary = "#e0a43b"
    public var serif = true
    public var iconStyle: IconStyle = .round
    public var ink: String?
    public var paper: String?
    public var nameFont: String?
    public var nameScale: Double?
    /// 300, 400 ou 700.
    public var nameWeight: Int?
    /// Interlettrage en fraction du corps.
    public var nameSpacing: Double?
    public var nameUppercase: Bool?
    public var jobFont: String?
    public var jobScale: Double?
    public var contactFont: String?
    public var contactScale: Double?
    public var photoScale: Double?
    /// Marge ajoutée au-dessus et au-dessous du texte, dans les cartouches, en points.
    public var cardPadding: Double?
    /// `nil` : animé si le modèle le permet.
    public var animated: Bool?

    public var isAnimated: Bool { layout.canAnimate && (animated ?? true) }

    public init(layout: SignatureLayout = .vitrine) {
        self.layout = layout
        serif = [.vitrine, .portrait, .etiquettes].contains(layout)
        iconStyle = layout == .aplat ? .rounded : (layout == .carte ? .outline : .round)
        accent = layout.palette.accent
    }

    /// La couleur d'accent réellement affichée. Sur le fond sombre de « Nuit », le bleu foncé d'origine
    /// serait illisible : tant qu'il n'a pas été changé, c'est l'or du modèle qui sert.
    public var shownAccent: String { layout == .nuit && accent == layout.palette.accent ? secondary : accent }

    public static let accents = ["#12355b", "#0369a1", "#1f6f54", "#7a2e4d", "#b4410e", "#4b3f8f", "#222222"]
    /// Polices du Mac pour le nom et la fonction (envoyées en image).
    public static let displayFonts = ["Helvetica", "Avenir Next", "Futura", "Gill Sans", "Optima", "Georgia", "Baskerville", "Didot", "American Typewriter", "Copperplate", "SignPainter", "Snell Roundhand", "Menlo"]
    /// Polices présentes chez presque tous les destinataires, pour les coordonnées en vrai texte.
    public static let webFonts = ["Helvetica", "Georgia", "Verdana", "Trebuchet MS", "Times New Roman", "Courier New"]
}

/// Une signature enregistrée.
public struct MailSignature: Sendable, Equatable, Identifiable {
    public struct Content: Codable, Sendable, Equatable {
        public var profile = SignatureProfile()
        public var recipe = StyleRecipe()
        public var crop = PhotoCrop()
        public var photoFile: String?
        public var logoFile: String?
        public init() {}
    }
    public var id: Int64
    public var name: String
    public var isDefault: Bool
    public var content: Content
    public init(id: Int64 = 0, name: String, isDefault: Bool = false, content: Content = Content()) {
        self.id = id
        self.name = name
        self.isDefault = isDefault
        self.content = content
    }
}

/// Modèle tiré d'un exemple.
public struct LearnedRecipe: Sendable, Equatable, Identifiable {
    public var id: Int64
    public var name: String
    public var source: String
    public var recipe: StyleRecipe
    public init(id: Int64 = 0, name: String, source: String, recipe: StyleRecipe) {
        self.id = id
        self.name = name
        self.source = source
        self.recipe = recipe
    }
}
