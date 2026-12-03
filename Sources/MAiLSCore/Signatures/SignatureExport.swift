import Foundation

/// Les logiciels proposés à l'export d'une signature, et les fichiers à écrire
/// (maquette `maquettes/signatures_export.html`).
public enum SignatureExport {
    public enum Target: String, CaseIterable, Sendable, Identifiable {
        case appleMail, gmail, outlook, thunderbird, iphone, files
        public var id: String { rawValue }
    }

    /// Page HTML complète, images incorporées.
    public static func document(_ rendered: RenderedSignature) -> String {
        "<!DOCTYPE html>\n<html>\n<head>\n<meta charset=\"utf-8\">\n</head>\n<body>\n\(rendered.selfContainedHTML)\n</body>\n</html>\n"
    }

    /// Les images jointes, sous un nom de fichier.
    public static func images(_ rendered: RenderedSignature) -> [(name: String, data: Data)] {
        rendered.attachments.map { file in
            let stem = file.contentID.prefix { $0 != "@" }.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "-" }
            return (String(stem) + (file.mimeType == "image/gif" ? ".gif" : ".png"), file.png)
        }
    }

    /// Nom de fichier tiré du nom de la signature.
    public static func fileName(_ name: String) -> String {
        let clean = name.components(separatedBy: CharacterSet(charactersIn: "/:\\\n\r\t")).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return clean.isEmpty ? "signature" : String(clean.prefix(80))
    }
}
