import Foundation
import MAiLSCore
import Observation

/// État du classement proposé (réglages, pré-apprentissage, dernier déplacement).
@MainActor
@Observable
final class SortingState {
    private static let enabledKey = "sortEnabled"
    private static let excludedKey = "sortExcluded"

    var enabled = UserDefaults.standard.object(forKey: SortingState.enabledKey) as? Bool ?? true {
        didSet { UserDefaults.standard.set(enabled, forKey: Self.enabledKey) }
    }
    /// Chemins écartés ; `nil` : le choix par défaut (selon le rôle des dossiers).
    var excluded: Set<String>? = UserDefaults.standard.stringArray(forKey: SortingState.excludedKey).map(Set.init) {
        didSet { UserDefaults.standard.set(excluded.map(Array.init), forKey: Self.excludedKey) }
    }
    var stats = SortStats()
    /// (dossiers lus, dossiers à lire) pendant un pré-apprentissage.
    var progress: (done: Int, total: Int)?
    var error: String?
    /// Feuille « Déplacer dans… » ouverte sur la fenêtre.
    var picking = false
    var moved: Moved?
    @ObservationIgnored var task: Task<Void, Never>?

    struct Moved: Equatable {
        let name: String
        let ids: [Int64]
    }

    func proposes(_ folder: FolderSummary) -> Bool {
        if let excluded { return !excluded.contains(folder.path) }
        return !["inbox", "sent", "drafts", "trash", "junk", "archive"].contains(folder.role ?? "")
    }
}

extension AppModel {
    /// « Parent › Dossier », ou le nom du rôle.
    func shortName(_ folder: FolderSummary) -> String {
        guard folder.role == nil else { return displayName(for: folder) }
        let parts = folder.displayPath.components(separatedBy: folder.delimiter)
        return parts.suffix(2).joined(separator: " › ")
    }

    /// Dossiers où l'on peut ranger le message choisi.
    var destinations: [FolderSummary] { folders.filter { $0.id != selectedFolderID } }

    func suggestions() -> [(suggestion: SortSuggestion, folder: FolderSummary)] {
        guard sorting.enabled, let accountID = account?.id, let folderID = selectedFolderID, let uid = selectedMessage?.uid,
              let sample = try? store.sortSample(folderID: folderID, uid: uid)
        else { return [] }
        let allowed = destinations.filter(sorting.proposes)
        let found = (try? store.sortSuggestions(sample, accountID: accountID, allowed: Set(allowed.map(\.path)))) ?? []
        return found.compactMap { one in allowed.first { $0.path == one.folder }.map { (one, $0) } }
    }

    func refreshSortStats() async {
        guard let accountID = account?.id else { return }
        sorting.stats = (try? await store.sortStats(accountID: accountID)) ?? SortStats()
    }

    func startPrelearning() {
        guard sorting.progress == nil, let session else { return }
        let chosen = folders.filter(sorting.proposes)
        sorting.error = nil
        sorting.progress = (0, chosen.count)
        let store = store, secrets = secrets, state = sorting
        sorting.task = Task { [weak self] in
            do {
                try await session.prelearn(folders: chosen, store: store, secrets: secrets) { done, total in
                    Task { @MainActor in if state.progress != nil { state.progress = (done, total) } }
                }
            } catch is CancellationError {
            } catch {
                state.error = error.localizedDescription
            }
            state.progress = nil
            await self?.refreshSortStats()
        }
    }

    func stopPrelearning() {
        sorting.task?.cancel()
        sorting.progress = nil
    }

    func forgetSorting() {
        stopPrelearning()
        guard let accountID = account?.id else { return }
        Task {
            try? await store.forgetSorting(accountID: accountID)
            await refreshSortStats()
        }
    }
}
