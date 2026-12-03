import Foundation

/// Réglages des alertes d'arrivée. Désactivées au départ.
public struct NotificationSettings: Codable, Equatable, Sendable {
    public enum Audience: String, Codable, CaseIterable, Sendable { case everyone, chosen }
    public enum Content: String, Codable, CaseIterable, Sendable { case subject, preview, nothing }

    public struct Person: Codable, Equatable, Sendable, Identifiable {
        public var address: String
        public var name: String?
        public var id: String { address }
        public init(address: String, name: String? = nil) {
            self.address = address.lowercased()
            self.name = name
        }
    }

    public var enabled = false
    public var audience = Audience.everyone
    public var content = Content.subject
    public var sound = true
    public var chosen: [Person] = []

    public init() {}

    public func wants(from address: String?) -> Bool {
        guard enabled else { return false }
        if audience == .everyone { return true }
        guard let address = address?.lowercased() else { return false }
        return chosen.contains { $0.address == address }
    }

    /// Ajoute une adresse saisie ; faux si ce n'en est pas une.
    public mutating func choose(_ input: String, name: String? = nil) -> Bool {
        let address = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let parts = address.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, parts[1].contains("."), !address.contains(" ") else { return false }
        if !chosen.contains(where: { $0.address == address }) { chosen.append(Person(address: address, name: name)) }
        return true
    }
}

/// Un message tout juste arrivé, à annoncer.
public struct IncomingMail: Sendable, Equatable {
    public var folderID: Int64
    public var uid: UInt32
    public var fromName: String?
    public var fromEmail: String?
    public var subject: String
}
