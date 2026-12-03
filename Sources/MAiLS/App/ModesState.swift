import Foundation
import MAiLSCore
import Observation

/// La liste classique et les trois modes (maquette `maquettes/modes.html`).
enum ViewMode: String, CaseIterable, Identifiable {
    case list, flux, people, board
    var id: String { rawValue }
    var title: String { L("mode.\(rawValue)") }
    static let optional: [ViewMode] = [.flux, .people, .board]
}

/// Ce que les modes lisent d'un message ouvert.
struct ModeText: Sendable {
    var text: String
    var files: [String]
}

enum FluxPile: String, CaseIterable {
    case archived, snoozed, replied, trashed
}

/// La dernière décision du Flux, pour « Annuler ».
struct FluxStep {
    let pile: FluxPile?
    let message: ModeMessage
    var moveIDs: [Int64] = []
    var snoozed: String?
}

/// Le dernier message d'information d'un mode, avec « Annuler » quand c'est possible.
struct ModeToast: Equatable {
    let id = UUID()
    let text: String
    var undo = false
}

@MainActor
@Observable
final class ModesState {
    private static let enabledKey = "modes.enabled"
    private static let seenKey = "modes.seen"

    /// Tous désactivés à l'installation.
    private(set) var enabled: Set<ViewMode> = Set((UserDefaults.standard.stringArray(forKey: ModesState.enabledKey) ?? []).compactMap(ViewMode.init))
    var current = ViewMode.list
    /// Fiche d'explication ouverte.
    var explaining: ViewMode?
    var toast: ModeToast?
    var texts: [String: ModeText] = [:]
    @ObservationIgnored var loading: Set<String> = []

    // Flux
    var queue: [ModeMessage] = []
    var skipped: Set<String> = []
    var piles: [FluxPile: Int] = [:]
    /// Réponse écrite sous la carte ; `nil` : la barre de boutons est montrée.
    var fluxReply: String?
    @ObservationIgnored var history: [FluxStep] = []

    // Personnes
    var people = People()
    /// Adresse choisie ; `ModesState.others` : lettres et alertes.
    var person: String?
    static let others = "*"
    var exchange: [ModeMessage] = []
    var personSearch = ""
    var personReply = ""
    var filesShown = true
    var viewed: Set<String> = []

    // Tableau
    var cards: [BoardCard] = []
    var cardFilter = ""
    var openedCard: String?
    var focusFilterTick = 0

    /// Les choix du sélecteur : la liste, puis les modes activés.
    var choices: [ViewMode] { [.list] + ViewMode.optional.filter(enabled.contains) }

    func setEnabled(_ mode: ViewMode, _ on: Bool) {
        if on { enabled.insert(mode) } else { enabled.remove(mode) }
        UserDefaults.standard.set(enabled.map(\.rawValue).sorted(), forKey: Self.enabledKey)
    }

    /// Vrai la première fois qu'on ouvre ce mode.
    func firstVisit(_ mode: ViewMode) -> Bool {
        var seen = UserDefaults.standard.stringArray(forKey: Self.seenKey) ?? []
        guard !seen.contains(mode.rawValue) else { return false }
        seen.append(mode.rawValue)
        UserDefaults.standard.set(seen, forKey: Self.seenKey)
        return true
    }

    func show(_ text: String, undo: Bool = false) {
        let next = ModeToast(text: text, undo: undo)
        toast = next
        Task {
            try? await Task.sleep(for: AppModel.undoDelay)
            if toast == next { toast = nil }
        }
    }

    func reset() {
        queue = []
        skipped = []
        piles = [:]
        fluxReply = nil
        history = []
        exchange = []
        personReply = ""
        openedCard = nil
        toast = nil
    }
}
