import MAiLSCore
import SwiftUI

/// Pictogramme et couleur d'un dossier : fixes pour les principaux, selon le dossier racine pour les autres.
enum FolderLook {
    static func symbol(_ folder: FolderSummary?) -> String {
        switch folder?.role {
        case "inbox": "tray"
        case "sent": "paperplane"
        case "drafts": "doc"
        case "archive": "archivebox"
        case "trash": "trash"
        case "junk": "xmark.bin"
        default: "folder"
        }
    }

    static func color(_ folder: FolderSummary) -> Color {
        switch folder.role {
        case "inbox": Theme.blue
        case "sent": Theme.cyan
        case "drafts": Theme.orange
        case "archive": Theme.indigo
        case "trash": Theme.red
        case "junk": Theme.green
        default: color(rootPath: FolderTree.breadcrumb(for: folder).first?.path ?? folder.path)
        }
    }

    static func color(rootPath: String) -> Color {
        Theme.palette[Identicon.colorIndex(for: rootPath, count: Theme.palette.count)]
    }
}
