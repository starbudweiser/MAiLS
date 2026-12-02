import Foundation

/// Réseaux proposés dans une signature.
public enum SocialNetwork: String, Codable, Sendable, CaseIterable, Identifiable {
    case linkedin, instagram, x, facebook, youtube, behance, dribbble, github, tiktok, whatsapp, bluesky, mastodon
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .linkedin: "LinkedIn"
        case .instagram: "Instagram"
        case .x: "X"
        case .facebook: "Facebook"
        case .youtube: "YouTube"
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
            ("facebook.com", .facebook), ("youtube.com", .youtube), ("behance.net", .behance), ("dribbble.com", .dribbble),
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
    case round, rounded, square, portrait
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
    case vitrine, aplat, colonnes, pied, carte, portrait, nuit, manuscrite, campagne, compact

    public var usesPhoto: Bool { self != .colonnes && self != .campagne && self != .compact }
    public var usesLogo: Bool { self == .colonnes || self == .pied || self == .campagne }
    public var usesBanner: Bool { self == .vitrine || self == .campagne }
}

/// Mise en forme : les dix modèles sont des recettes, les modèles appris aussi.
public struct StyleRecipe: Codable, Sendable, Equatable {
    public var layout: SignatureLayout = .vitrine
    public var accent = "#12355b"
    public var secondary = "#e0a43b"
    public var serif = true
    public var iconStyle: IconStyle = .round
    public init(layout: SignatureLayout = .vitrine) {
        self.layout = layout
        serif = [.vitrine, .portrait].contains(layout)
        iconStyle = layout == .aplat ? .rounded : (layout == .carte ? .outline : .round)
    }

    public static let accents = ["#12355b", "#0369a1", "#1f6f54", "#7a2e4d", "#b4410e", "#4b3f8f", "#222222"]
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
