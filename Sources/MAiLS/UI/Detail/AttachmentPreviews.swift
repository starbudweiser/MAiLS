import AppKit
import PDFKit
import QuickLookThumbnailing
import SwiftUI
import MAiLSCore

/// Aperçus des pièces jointes sous le message et dans le panneau d'écriture, comme Apple Mail
/// (maquette `maquettes/apercu_pj.html`, A ; B en réglage).
enum AttachmentPreviewStyle: String, CaseIterable {
    case large, thumbs, none
    var label: String { L("att.previews.\(rawValue)") }
}

@MainActor
@Observable
final class AttachmentPrefs {
    static let shared = AttachmentPrefs()
    var style = UserDefaults.standard.string(forKey: "attachments.preview").flatMap(AttachmentPreviewStyle.init) ?? .large {
        didSet { UserDefaults.standard.set(style.rawValue, forKey: "attachments.preview") }
    }
}

/// Une première page ou une image, rendue par le Coup d'œil de macOS (rien n'est exécuté).
struct AttachmentThumb: @unchecked Sendable {
    let image: NSImage
    let png: Data
    /// Nombre de pages d'un PDF ; `nil` pour le reste.
    let pages: Int?
}

extension AttachmentKind {
    /// Au-delà, pas d'aperçu automatique : la pastille suffit (aperçu au clic).
    static let previewLimit = 20_000_000
    var previewable: Bool { self == .image || self == .pdf || self == .document || self == .sheet }
}

enum Thumbnailer {
    private static var folder: URL { FileManager.default.temporaryDirectory.appendingPathComponent("thumbs", isDirectory: true) }

    /// 560 pt de large au plus (le double en pixels), la hauteur suit la page.
    static func make(_ data: Data, filename: String) async -> AttachmentThumb? {
        let dir = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let url = dir.appendingPathComponent(AttachmentFile.safeName(filename))
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: url)
        } catch { return nil }
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 560, height: 800), scale: 2, representationTypes: .thumbnail)
        guard let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else { return nil }
        let cg = rep.cgImage
        guard let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { return nil }
        let image = NSImage(cgImage: cg, size: CGSize(width: CGFloat(cg.width) / 2, height: CGFloat(cg.height) / 2))
        let pages = AttachmentKind(filename: filename) == .pdf ? PDFDocument(url: url)?.pageCount : nil
        return AttachmentThumb(image: image, png: png, pages: pages)
    }
}

/// Bleu de la ligne choisie dans la colonne de gauche (il suit la teinte réglée ; ciel sans teinte).
enum AttachmentChipLook {
    @MainActor static var tint: SelectionTint { ColorPrefs.shared.sidebarTint ?? .sky }
    @MainActor static var fill: Color { tint.chosenRow }
    @MainActor static var tile: Color { Color(nsColor: tint.pastel) }
    @MainActor static var ink: Color { Color(nsColor: tint.ink) }
}

/// Bloc ajouté sous le message affiché en mode Original : centré, sous un filet pointillé. Un clic ouvre le Coup d'œil
/// par le lien `mails-att://<rang>`, intercepté par la vue web.
enum AttachmentPreviewHTML {
    static let scheme = "mails-att"
    /// Les images viennent de l'appli par ce schéma (`ThumbSchemeHandler`) : le document reste léger.
    static let imageScheme = "mails-thumb"

    /// Adresse de l'aperçu d'un rang pour un message (`key` : dossier-uid).
    static func imageHost(_ key: String, _ position: Int) -> String { "t\(key)-\(position)" }

    static func inject(_ html: String, key: String, attachments: [AttachmentInfo], thumbs: [Int: AttachmentThumb], style: AttachmentPreviewStyle) -> String {
        guard style != .none, !attachments.isEmpty else { return html }
        let block = self.block(key: key, attachments: attachments, thumbs: thumbs, style: style)
        guard !block.isEmpty else { return html }
        let html = html.replacingOccurrences(of: "img-src data:", with: "img-src data: \(imageScheme):")
        if let range = html.range(of: "</body>", options: [.caseInsensitive, .backwards]) {
            return html.replacingCharacters(in: range, with: block + "</body>")
        }
        return html + block
    }

    private static func block(key: String, attachments: [AttachmentInfo], thumbs: [Int: AttachmentThumb], style: AttachmentPreviewStyle) -> String {
        let caption = "font:11px -apple-system,sans-serif;color:#5c533d;margin-top:6px;text-align:center"
        var shown: [String] = [], notes: [String] = []
        for item in attachments {
            let name = escape(item.filename)
            if let thumb = thumbs[item.position] {
                let src = "\(imageScheme)://\(imageHost(key, item.position))/apercu.png"
                let pages = thumb.pages.map { " · " + escape(L("att.page", $0)) } ?? ""
                if style == .large {
                    // Côte à côte quand il y en a plusieurs (270 px au plus chacun), seul : jusqu'à 560 px.
                    let cap = thumbs.count > 1 ? 270 : 560
                    shown.append("""
                        <div style="display:inline-block;vertical-align:top;width:\(thumbs.count > 1 ? "calc(50% - 16px)" : "100%");max-width:\(cap)px;margin:0 7px 14px">\
                        <a href="\(scheme)://\(item.position)" style="display:block;text-decoration:none">\
                        <img src="\(src)" alt="" style="display:block;width:100%;height:auto;border-radius:3px;box-shadow:0 1px 3px rgba(0,0,0,.25)">\
                        <div style="\(caption);overflow-wrap:anywhere">\(name)\(pages)</div></a>\
                        \(saveLink(item.position))</div>
                        """)
                } else {
                    shown.append("""
                        <div style="display:inline-block;vertical-align:top;width:150px;margin:0 7px 14px">\
                        <a href="\(scheme)://\(item.position)" style="display:block;text-decoration:none">\
                        <img src="\(src)" alt="" style="display:block;width:150px;height:auto;max-height:196px;object-fit:contain;border-radius:3px;box-shadow:0 1px 3px rgba(0,0,0,.25)">\
                        <div style="\(caption);overflow-wrap:anywhere">\(name)\(pages)</div></a>\
                        \(saveLink(item.position))</div>
                        """)
                }
            } else if !AttachmentKind(filename: item.filename).previewable || item.size > AttachmentKind.previewLimit {
                notes.append("<div style=\"\(caption)\">\(escape(L("att.noPreview", item.filename, fileSize(item.size))))</div>")
            }
        }
        guard !shown.isEmpty else { return "" }
        let body = "<div style=\"text-align:center\">\(shown.joined())</div>"
        return """
            <div style="clear:both;margin:20px auto 8px;padding-top:14px;border-top:1px dashed rgba(43,38,25,.2);max-width:720px;text-align:center">\
            \(body)\(notes.joined())</div>
            """
    }

    /// « Enregistrer » sous l'aperçu : le lien `mails-att://<rang>/save` est intercepté par la vue web.
    private static func saveLink(_ position: Int) -> String {
        "<div style=\"font:11px -apple-system,sans-serif;text-align:center;margin:2px 0 0\">"
            + "<a href=\"\(scheme)://\(position)/save\" style=\"color:#2f5f8f\">\(escape(L("att.save")))</a></div>"
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}

/// Les mêmes aperçus en SwiftUI : mode Lecture et panneau d'écriture.
struct AttachmentPreviewStack: View {
    struct Item: Identifiable {
        let id: String
        let name: String
        let thumb: AttachmentThumb
        var onOpen: (() -> Void)?
        var onRemove: (() -> Void)?
        /// « Insérer dans le texte » (images du panneau d'écriture).
        var onInsert: (() -> Void)?
    }
    let items: [Item]
    let style: AttachmentPreviewStyle
    /// Hauteur d'un grand aperçu au plus (le panneau d'écriture garde de quoi écrire).
    var maxHeight: CGFloat = .infinity

    var body: some View {
        if style == .large {
            WrapLayout(spacing: 14, centered: true) { ForEach(items) { large($0) } }.frame(maxWidth: .infinity)
        } else if style == .thumbs {
            WrapLayout(spacing: 14, centered: true) { ForEach(items) { small($0) } }.frame(maxWidth: .infinity)
        }
    }

    private func caption(_ item: Item) -> String {
        item.name + (item.thumb.pages.map { " · " + L("att.page", $0) } ?? "")
    }

    /// Côte à côte, à la ligne quand la colonne est pleine : 270 pt de large au plus chacun s'il y en a plusieurs,
    /// 560 pt seul ; la hauteur reste bornée par `maxHeight`.
    private func large(_ item: Item) -> some View {
        let size = item.thumb.image.size
        let ratio = size.height / max(size.width, 1)
        var width = min(items.count > 1 ? 270 : 560, size.width)
        if width * ratio > maxHeight { width = maxHeight / max(ratio, 0.01) }
        return VStack(spacing: 6) {
            picture(item).frame(width: width, height: width * ratio)
            Text(caption(item)).font(Theme.font(11)).foregroundStyle(Theme.textMuted).lineLimit(1).truncationMode(.middle)
                .frame(width: width)
        }
    }

    private func small(_ item: Item) -> some View {
        VStack(spacing: 6) {
            picture(item).frame(width: 150).frame(maxHeight: 196)
            Text(caption(item)).font(Theme.font(11)).foregroundStyle(Theme.textMuted).multilineTextAlignment(.center)
                .lineLimit(2).frame(width: 150)
        }
    }

    private func picture(_ item: Item) -> some View {
        Image(nsImage: item.thumb.image).resizable().aspectRatio(contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
            .contentShape(Rectangle())
            .onTapGesture { item.onOpen?() }
            .overlay(alignment: .topTrailing) {
                if let remove = item.onRemove {
                    Button(action: remove) {
                        Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.text)
                            .frame(width: 18, height: 18).background(Circle().fill(Theme.control))
                            .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
                    }
                    .buttonStyle(.plain).offset(x: 6, y: -6)
                    .accessibilityLabel(L("compose.removeFile", item.name))
                }
            }
            .modifier(OptionalHint(text: item.onRemove == nil ? L("att.preview") : nil))
            .contextMenu {
                if let insert = item.onInsert { Button(L("compose.image.insert"), action: insert) }
            }
    }
}
