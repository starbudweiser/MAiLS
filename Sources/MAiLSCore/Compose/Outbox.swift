import Foundation

/// Un message qui attend de partir : dans le délai d'annulation, ou à une heure choisie.
public struct OutboxItem: Sendable, Codable, Identifiable {
    public enum State: Sendable, Codable, Equatable {
        /// Partira à `sendAt`.
        case waiting
        /// Remis au serveur, pas encore confirmé.
        case sending
        /// L'heure est passée sans que MAiLS soit ouvert : à confirmer.
        case missed
        /// MAiLS s'est arrêté pendant l'envoi : le message est peut-être parti.
        case interrupted
        /// Refus ou panne : rien ne repart sans une demande.
        case failed(String)
        /// Brouillon mis de côté : il ne part pas.
        case shelved
    }

    public var id: UUID
    public var accountKey: String
    public var draft: Draft
    public var draftKey: String
    public var message: OutgoingMessage
    public var sendAt: Date
    /// Heure choisie par l'utilisateur (sinon : simple délai d'annulation).
    public var scheduled: Bool
    public var state: State

    public init(accountKey: String, draft: Draft, draftKey: String, message: OutgoingMessage, sendAt: Date, scheduled: Bool) {
        id = UUID()
        self.accountKey = accountKey
        self.draft = draft
        self.draftKey = draftKey
        self.message = message
        self.sendAt = sendAt
        self.scheduled = scheduled
        state = .waiting
    }

    /// Au lancement, rien ne part tout seul de ce qui aurait dû partir pendant que MAiLS était fermé.
    public func reviewedAtLaunch(now: Date) -> OutboxItem {
        var item = self
        switch state {
        case .sending: item.state = .interrupted
        case .waiting: if !scheduled || sendAt <= now { item.state = .missed }
        case .missed, .interrupted, .failed, .shelved: break
        }
        return item
    }

    /// Que faire d'un message pendant que MAiLS tourne. Une heure très dépassée (Mac en veille) se confirme.
    public enum Action: Equatable { case wait, send, askAgain }

    public func action(now: Date) -> Action {
        guard state == .waiting else { return .wait }
        let late = now.timeIntervalSince(sendAt)
        if late < 0 { return .wait }
        return scheduled && late > 300 ? .askAgain : .send
    }
}

/// La boîte d'envoi sur disque : un fichier par message.
public struct OutboxStore: Sendable {
    let folder: URL

    public init(folder: URL) { self.folder = folder }

    private func file(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).json") }

    public func load() -> [OutboxItem] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { url in (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(OutboxItem.self, from: $0) } }
            .sorted { $0.sendAt < $1.sendAt }
    }

    public func save(_ item: OutboxItem) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(item).write(to: file(item.id), options: .atomic)
    }

    public func delete(_ id: UUID) throws {
        guard FileManager.default.fileExists(atPath: file(id).path) else { return }
        try FileManager.default.removeItem(at: file(id))
    }

    public func deleteAll() { try? FileManager.default.removeItem(at: folder) }
}

/// Les heures proposées par « Envoyer plus tard ».
public enum SendSchedule {
    public enum Preset: Sendable, Equatable { case tonight, tomorrow, monday }

    public static func presets(now: Date, calendar: Calendar, tonightHour: Int = 21) -> [(preset: Preset, date: Date)] {
        func at(_ hour: Int, daysAhead: Int) -> Date? {
            calendar.date(byAdding: .day, value: daysAhead, to: now).flatMap { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: $0) }
        }
        var list: [(Preset, Date)] = []
        if let tonight = at(tonightHour, daysAhead: 0), tonight > now.addingTimeInterval(300) { list.append((.tonight, tonight)) }
        if let tomorrow = at(8, daysAhead: 1) { list.append((.tomorrow, tomorrow)) }
        // Prochain lundi, jamais le même jour que « demain ».
        let weekday = calendar.component(.weekday, from: now)
        var days = (2 - weekday + 7) % 7
        if days <= 1 { days += 7 }
        if let monday = at(9, daysAhead: days) { list.append((.monday, monday)) }
        return list.map { (preset: $0.0, date: $0.1) }
    }
}

/// « Ci-joint… » sans pièce jointe.
public enum AttachmentReminder {
    private static let words = ["ci-joint", "ci joint", "pièce jointe", "piece jointe", "pièces jointes", "en pj", "attached", "attachment",
                                "adjunto", "adjunta", "allegato", "allegata", "in allegato"]

    /// Seul le texte écrit compte, pas le message repris.
    public static func seemsMissing(_ draft: Draft) -> Bool {
        guard draft.attachments.isEmpty else { return false }
        var written = draft.body
        if let header = draft.quoteHeader, let range = written.range(of: header, options: .backwards) { written = String(written[..<range.lowerBound]) }
        let text = (draft.subject + " " + written).lowercased()
        return words.contains { word in
            text.range(of: "\\b\(NSRegularExpression.escapedPattern(for: word))s?\\b", options: .regularExpression) != nil
        }
    }
}
