import Contacts
import MAiLSCore
import SwiftUI

/// Demande de blocage affichée sur la fenêtre.
struct BlockRequest: Identifiable, Equatable {
    let id = UUID()
    let address: String
    let name: String?
    /// L'utilisateur a déjà écrit à cette adresse : on le lui rappelle avant de bloquer.
    var isCorrespondent: Bool
}

extension Verdict {
    var title: String { self == .suspect ? L("filter.view.suspects") : L("filter.view.ads") }
    var symbol: String { self == .suspect ? "exclamationmark.triangle" : "megaphone" }
    var color: Color { self == .suspect ? Theme.red : Theme.orange }
}

extension AppModel {
    func refreshFilterState() async {
        guard let id = account?.id else { return }
        if let stats = try? await store.filterStats(accountID: id), stats != filterStats { filterStats = stats }
        if let settings = try? await store.filterSettings(), settings != filterSettings { filterSettings = settings }
        if let list = try? await store.blockedSenders(), list != blockedSenders { blockedSenders = list }
        if let list = try? await store.trustedSenders(), list != trustedSenders { trustedSenders = list }
        await reloadDetail()
    }

    private func reloadDetail() async {
        guard let folderID = messageFolderID, let uid = selectedUID else { return }
        let detail = try? await store.filterDetail(folderID: folderID, uid: uid)
        if selectedUID == uid, detail != filterDetail { filterDetail = detail }
        await reloadUnsubscribed()
    }

    /// À l'ouverture : les liens et les pièces jointes complètent l'avis tiré des en-têtes.
    func examine(_ message: ReadableMessage, folderID: Int64, uid: UInt32) async {
        let role = folders.first { $0.id == folderID }?.role
        if role != "sent", role != "drafts" {
            let reasons = PhishingScorer.bodyReasons(links: message.links, attachments: message.attachments.map(\.filename))
            try? await store.addBodyReasons(reasons, folderID: folderID, uid: uid)
        }
        await reloadDetail()
    }

    var isSuspectOpen: Bool { filterDetail?.verdict == .suspect }
    var linksDisabled: Bool { isSuspectOpen && filterSettings.disableLinks }
    /// Classement du message choisi : celui de la ligne tant que le détail n'est pas relu (clic droit juste après le choix).
    var selectedVerdict: Verdict? { filterDetail?.verdict ?? selectedMessage?.verdict }
    var selectedIsAd: Bool { selectedVerdict == .ad }
    var selectedIsSuspect: Bool { selectedVerdict == .suspect }

    /// Adresse du message choisi, si elle peut être bloquée (pas la sienne).
    var senderToBlock: String? {
        guard let email = selectedMessage?.fromEmail, let pattern = BlockedSender.normalize(email),
              pattern != account?.username.lowercased() else { return nil }
        return pattern
    }

    func requestBlock() {
        guard let address = senderToBlock else { return }
        let name = selectedMessage?.fromName
        Task {
            let known = (try? await store.correspondents(among: [address], since: 0))?.contains(address) ?? false
            blockRequest = BlockRequest(address: address, name: name, isCorrespondent: known)
        }
    }

    func block(_ pattern: String, name: String?, action: BlockAction, includingExisting: Bool) {
        blockRequest = nil
        guard let session else { return }
        let sender = BlockedSender(pattern: pattern, name: pattern.hasPrefix("@") ? nil : name, action: action)
        // Le message ouvert part avec les autres : la liste passe au suivant.
        if includingExisting, let open = senderToBlock, BlockedSender.match(open, in: [sender.pattern: sender]) != nil {
            advanceAfterJudging(leavingFolder: true)
        }
        Task {
            try? await session.block(sender, includingExisting: includingExisting)
            await refreshFilterState()
        }
    }

    /// Bouton du bandeau d'hameçonnage : bloque l'adresse et range ce message (annulable). Un correspondant connu passe
    /// par la feuille de blocage : son adresse a pu être usurpée.
    func blockAndJunk() {
        guard let address = senderToBlock else { move(toRole: "junk"); return }
        let name = selectedMessage?.fromName
        Task {
            if (try? await store.correspondents(among: [address], since: 0))?.contains(address) == true {
                blockRequest = BlockRequest(address: address, name: name, isCorrespondent: true)
                return
            }
            _ = try? await store.block([BlockedSender(pattern: address, name: name)])
            move(toRole: "junk")
        }
    }

    func judge(_ verdict: Verdict) {
        guard let folderID = messageFolderID, let uid = selectedUID else { return }
        if verdict != smartFilter { advanceAfterJudging() }
        Task {
            try? await store.judge(folderID: folderID, uid: uid, as: verdict)
            await refreshFilterState()
        }
    }

    func toggleAd() { judge(selectedIsAd ? .normal : .ad) }

    func saveFilterSettings(_ settings: FilterSettings) {
        filterSettings = settings
        Task {
            try? await store.saveFilterSettings(settings)
            await session?.refilter()
        }
    }

    func unblock(_ pattern: String) {
        Task { try? await store.unblock(pattern); await refreshFilterState() }
    }

    /// Rend faux si la saisie n'est pas une adresse ou un domaine blocable.
    func addBlocked(_ input: String) -> Bool {
        guard BlockedSender.normalize(input) != nil else { return false }
        let sender = BlockedSender(pattern: input, action: filterSettings.blockedAction)
        Task { _ = try? await store.block([sender]); await refreshFilterState() }
        return true
    }

    func addTrusted(_ input: String) -> Bool {
        guard BlockedSender.normalize(input) != nil else { return false }
        Task { try? await store.trust(input); await session?.refilter(); await refreshFilterState() }
        return true
    }

    /// Sortir un message des Indésirables vers la Réception veut dire « ce n'est pas indésirable » :
    /// l'expéditeur devient de confiance, sinon le filtre le renverrait aussitôt arrivé.
    func trustRestored(_ rows: [MessageSummary], from folderID: Int64?) {
        let junkIDs = Set(folders.filter { $0.role == "junk" }.map(\.id))
        let senders = Set(rows.compactMap { row -> String? in
            guard let folder = row.folderID ?? folderID, junkIDs.contains(folder) else { return nil }
            return row.fromEmail?.lowercased()
        })
        guard !senders.isEmpty else { return }
        Task {
            for sender in senders { try? await store.trust(sender) }
            await refreshFilterState()
        }
    }

    func removeTrusted(_ pattern: String) {
        Task { try? await store.distrust(pattern); await session?.refilter(); await refreshFilterState() }
    }

    func forgetLearning() {
        Task { try? await store.forgetLearning(); await session?.refilter(); await refreshFilterState() }
    }

    /// Ajoute les adresses importées ; `withNames` demande l'accès à Contacts pour retrouver les noms.
    func importBlocked(_ addresses: [String], withNames: Bool) async -> Int {
        let names = withNames ? await Self.contactNames(for: addresses) : [:]
        let action = filterSettings.blockedAction
        let senders = addresses.map { BlockedSender(pattern: $0, name: names[$0], source: .apple, action: action) }
        let added = (try? await store.block(senders)) ?? 0
        await refreshFilterState()
        return added
    }

    nonisolated private static func contactNames(for addresses: [String]) async -> [String: String] {
        let contacts = CNContactStore()
        guard (try? await contacts.requestAccess(for: .contacts)) == true else { return [:] }
        var result: [String: String] = [:]
        let keys = [CNContactFormatter.descriptorForRequiredKeys(for: .fullName)]
        for address in addresses where !address.hasPrefix("@") {
            let predicate = CNContact.predicateForContacts(matchingEmailAddress: address)
            if let found = try? contacts.unifiedContacts(matching: predicate, keysToFetch: keys).first,
               let name = CNContactFormatter.string(from: found, style: .fullName) {
                result[address] = name
            }
        }
        return result
    }
}
