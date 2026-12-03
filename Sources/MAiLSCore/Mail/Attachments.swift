import Foundation

public enum AttachmentKind: Int, Sendable, CaseIterable {
    case image, pdf, document, sheet, archive, code, other

    private static let extensions: [AttachmentKind: Set<String>] = [
        .image: ["jpg", "jpeg", "png", "gif", "heic", "webp", "tif", "tiff", "bmp"],
        .pdf: ["pdf"],
        .document: ["doc", "docx", "odt", "rtf", "txt", "md", "pages", "ppt", "pptx", "key", "odp", "ics", "eml", "vcf"],
        .sheet: ["xls", "xlsx", "ods", "csv", "numbers", "tsv"],
        .archive: ["zip", "rar", "7z", "gz", "tgz", "tar", "bz2", "xz"],
        // Programmes, scripts, installateurs, images disque et documents à macros : ils peuvent exécuter du code.
        .code: ["app", "command", "sh", "zsh", "bash", "csh", "tool", "scpt", "scptd", "applescript", "workflow", "action", "pkg", "mpkg",
                "dmg", "iso", "jar", "py", "pyc", "rb", "pl", "php", "js", "mjs", "vbs", "ps1", "bat", "cmd", "exe", "msi", "com", "scr",
                "terminal", "webloc", "inetloc", "fileloc", "url", "desktop", "html", "htm", "xhtml", "svg", "mht", "docm", "xlsm", "pptm",
                "webarchive", "afploc", "smbloc", "ftploc", "vncloc", "jnlp", "shtml", "xht", "osax", "bundle", "dylib", "framework", "pkpass",
                "mobileconfig", "prefpane", "kext", "plugin", "service", "shortcut", "apk", "lnk", "hta", "reg"],
    ]

    /// D'après le nom seul : c'est lui qui décidera de l'application qui ouvrira le fichier.
    public init(filename: String) {
        let suffix = (AttachmentFile.safeName(filename) as NSString).pathExtension.lowercased()
        self = Self.extensions.first { $0.value.contains(suffix) }?.key ?? .other
    }

    /// Ni aperçu ni ouverture pour ces fichiers.
    public var canRunCode: Bool { self == .code }
}

public enum AttachmentFile {
    /// Nom sûr pour écrire sur le disque : ni chemin, ni fichier caché, ni caractère invisible (qui masquerait l'extension).
    public static func safeName(_ name: String) -> String {
        let visible = String(String.UnicodeScalarView(name.unicodeScalars.filter {
            $0.value >= 32 && $0.value != 127 && !$0.properties.isBidiControl && $0.properties.generalCategory != .format
        }))
        var result = visible.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
            .trimmingCharacters(in: .whitespaces)
        while result.hasPrefix(".") { result.removeFirst() }
        while result.hasSuffix(".") || result.hasSuffix(" ") { result.removeLast() }
        if result.utf8.count > 200 {
            let suffix = (result as NSString).pathExtension.prefix(20)
            var stem = (result as NSString).deletingPathExtension
            while stem.utf8.count > 170 { stem.removeLast() }
            result = suffix.isEmpty ? stem : stem + "." + suffix
        }
        return result.isEmpty ? "pièce-jointe" : result
    }

    /// Un nom libre dans le dossier : « photo.jpg », puis « photo 2.jpg »…
    public static func freeURL(for name: String, in folder: URL, taken: (URL) -> Bool) -> URL {
        let safe = safeName(name) as NSString
        let stem = safe.deletingPathExtension, suffix = safe.pathExtension
        var url = folder.appendingPathComponent(safe as String)
        var number = 2
        while taken(url) {
            url = folder.appendingPathComponent(suffix.isEmpty ? "\(stem) \(number)" : "\(stem) \(number).\(suffix)")
            number += 1
        }
        return url
    }
}

/// Pièce jointe annoncée par le serveur (BODYSTRUCTURE), sans télécharger le fichier.
public struct AttachmentMeta: Sendable, Equatable {
    public var name: String
    public var contentType: String
    public var size: Int
    public init(name: String, contentType: String, size: Int) {
        self.name = name
        self.contentType = contentType
        self.size = size
    }
}
