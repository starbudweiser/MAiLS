@preconcurrency import Contacts
import Foundation
import MAiLSCore
import Observation

/// Adresses proposées pendant la saisie d'un destinataire : Contacts du Mac, puis adresses déjà échangées.
/// Rien ne quitte ce Mac ; la liste est relue au plus toutes les cinq minutes, à l'ouverture du panneau d'écriture.
@MainActor
@Observable
final class ContactDirectory {
    static let shared = ContactDirectory()

    private(set) var candidates: [ContactCandidate] = []
    @ObservationIgnored private var loadedAt = Date.distantPast
    @ObservationIgnored private var loading = false

    func refresh(store: MailStore) {
        guard !loading, Date().timeIntervalSince(loadedAt) > 300 else { return }
        loading = true
        Task {
            let exchanged = (try? await store.exchangedAddresses()) ?? []
            // Essais automatiques de la version dev : pas de fenêtre d'autorisation de macOS.
            let testing = Bundle.main.bundleIdentifier?.hasSuffix(".dev") == true && ProcessInfo.processInfo.environment["MAILS_DEV_ACCOUNT"] != nil
            let fromContacts = testing ? [] : await Self.readContacts()
            candidates = fromContacts + exchanged
            loadedAt = Date()
            loading = false
        }
    }

    func suggestions(for query: String, excluding: Set<String>) -> [ContactCandidate] {
        ContactSuggest.suggestions(for: query, in: candidates, excluding: excluding)
    }

    /// Demande l'accès la première fois (fenêtre de macOS) ; sans accord, seules les adresses échangées servent.
    nonisolated private static func readContacts() async -> [ContactCandidate] {
        await Task.detached(priority: .utility) { () -> [ContactCandidate] in
            let store = CNContactStore()
            guard (try? await store.requestAccess(for: .contacts)) == true else { return [] }
            let keys: [CNKeyDescriptor] = [CNContactFormatter.descriptorForRequiredKeys(for: .fullName),
                                           CNContactEmailAddressesKey as CNKeyDescriptor, CNContactOrganizationNameKey as CNKeyDescriptor]
            var found: [ContactCandidate] = []
            try? store.enumerateContacts(with: CNContactFetchRequest(keysToFetch: keys)) { contact, _ in
                let name = CNContactFormatter.string(from: contact, style: .fullName)
                let organization = contact.organizationName.isEmpty ? nil : contact.organizationName
                for address in contact.emailAddresses {
                    let email = (address.value as String).trimmingCharacters(in: .whitespaces)
                    guard email.contains("@") else { continue }
                    let label = address.label.map { CNLabeledValue<NSString>.localizedString(forLabel: $0) }
                    found.append(ContactCandidate(name: name ?? organization, email: email, label: label, organization: organization, source: .contacts))
                }
            }
            return found
        }.value
    }
}
