// Fenêtre « À propos » de MAiLS, d'après le modèle de Socle (swift/AboutWindow.swift). Mesures et ordre du contenu inchangés.
// MODÈLE DE RÉFÉRENCE de la fenêtre « À propos » (Socle, section « Fenêtre « À propos » »).
// Tirée de mDESK : pour une nouvelle appli, copier ce fichier, remplacer `import mDESKCore` et les clés L("about.*") par celles de l'appli,
// garder la structure, les mesures et l'ordre du contenu tels quels. Ne pas utiliser orderFrontStandardAboutPanel.
// Dépendances à copier avec ce fichier (appli de barre de menus) : WindowPresent.swift (window.present()), BrandStyle.swift
// (coloration de la lettre minuscule du nom, règle « Nom de l'appli ») et BrandName.swift (Brand.name : à remplacer par le nom de l'appli).
import AppKit
import SwiftUI

/// Fenêtre « À propos » : version, auteurs, licence. Textes dans les fichiers de langue (L).
/// Fenêtre à nous plutôt que le panneau standard, dont la zone de texte a une hauteur fixe qui rogne les textes longs.
@MainActor
enum About {
    private static var window: NSWindow?

    private static let sideMargin: CGFloat = 28
    private static let textWidth: CGFloat = 300

    static func show() {
        if window == nil { window = makeWindow() }
        if let host = NSApp.windows.first(where: { $0 !== window && $0.isVisible && $0.canBecomeMain }), let w = window {
            let f = host.frame
            w.setFrameOrigin(NSPoint(x: f.midX - w.frame.width / 2, y: f.midY - w.frame.height / 2))
        } else { window?.center() }
        window?.present()
    }

    private static func label(_ text: String, size: CGFloat = 12, bold: Bool = false, secondary: Bool = false) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        let font = bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        // Lettre minuscule du nom en couleur (règle Socle « Nom de l'appli »)
        field.attributedStringValue = BrandStyle.colored(NSAttributedString(string: text, attributes: [
            .font: font, .paragraphStyle: paragraph,
            .foregroundColor: secondary ? NSColor.secondaryLabelColor : NSColor.labelColor]))
        field.alignment = .center
        field.preferredMaxLayoutWidth = textWidth
        field.isSelectable = false
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(lessThanOrEqualToConstant: textWidth).isActive = true
        return field
    }

    // Lien « Soutenir » (règle Socle « Fenêtre À propos ») : facultatif et discret, seulement dans cette fenêtre.
    private static let supportURL = URL(string: "https://github.com/sponsors/starbudweiser")
    private final class SupportOpener: NSObject {
        @MainActor @objc func go() { if let url = About.supportURL { NSWorkspace.shared.open(url) } }
    }
    private static let supportOpener = SupportOpener()

    private static func supportLink() -> NSButton {
        let title = NSAttributedString(string: "♥ " + L("about.support"), attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor(Theme.text),
            .underlineStyle: NSUnderlineStyle.single.rawValue])
        let button = NSButton(title: "", target: supportOpener, action: #selector(SupportOpener.go))
        button.isBordered = false
        button.attributedTitle = title
        return button
    }

    private static func makeWindow() -> NSWindow {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"

        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 84).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 84).isActive = true

        let views: [NSView] = [
            icon,
            label(Brand.name, size: 17, bold: true),
            label(L("about.version", version, build), secondary: true),
            label(L("about.tagline")),
            label(L("about.authors"), bold: true),
            label(L("about.license")),
            label(L("about.disclaimer"), secondary: true),
            label(L("about.credit"), secondary: true),
            supportLink(),
        ]
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 12
        stack.setCustomSpacing(6, after: views[1])
        stack.setCustomSpacing(18, after: views[2])
        stack.edgeInsets = NSEdgeInsets(top: 28, left: sideMargin, bottom: 28, right: sideMargin)
        stack.translatesAutoresizingMaskIntoConstraints = false
        // Largeur fixée : le texte garde ses marges de chaque côté quelle que soit la langue.
        stack.widthAnchor.constraint(equalToConstant: textWidth + 2 * sideMargin).isActive = true

        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = L("about.menu")
        window.isReleasedWhenClosed = false
        window.backgroundColor = NSColor(Theme.floating)
        window.titlebarAppearsTransparent = true
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        window.contentView = content
        content.layoutSubtreeIfNeeded()
        content.layoutSubtreeIfNeeded() // les textes à la ligne ne connaissent leur hauteur qu'après une première passe
        window.setContentSize(content.fittingSize)
        return window
    }
}
