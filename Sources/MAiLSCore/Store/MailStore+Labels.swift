import Foundation
import GRDB

/// Étiquettes d'action : la couleur va au serveur (voir `MailAction.label`), l'échéance reste sur ce Mac.
extension MailStore {
    /// Hors Corbeille et Indésirables : une étiquette n'y attend plus rien.
    static let notBinClause = "m.folder_id NOT IN (SELECT id FROM folders WHERE role IN ('trash', 'junk'))"

    /// Messages étiquetés, par étiquette (un message présent dans deux dossiers compte une fois).
    public func labelCounts() async throws -> [FlagLabel: Int] {
        try await pool.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT (m.flags >> 5) & 7 AS color, COUNT(DISTINCT COALESCE(m.message_id, m.id)) AS n FROM messages m
                WHERE m.hidden = 0 AND m.flags & 4 != 0 AND \(Self.notBinClause) GROUP BY color
                """)
            var counts: [FlagLabel: Int] = [:]
            for row in rows { if let label = FlagLabel(appleColor: row["color"]) { counts[label] = row["n"] } }
            return counts
        }
    }

    /// Pose (ou retire, avec `nil`) l'échéance de ces messages.
    public func setDue(_ due: Date?, messageIDs: [String]) async throws {
        try await pool.write { db in
            for id in messageIDs {
                if let due {
                    try db.execute(sql: "INSERT OR REPLACE INTO label_dues(message_id, due) VALUES (?, ?)",
                                   arguments: [id, Int64(due.timeIntervalSince1970)])
                } else {
                    try db.execute(sql: "DELETE FROM label_dues WHERE message_id = ?", arguments: [id])
                }
            }
        }
    }

    /// Échéances choisies au clavier ou au menu : demain, vendredi (le prochain), lundi (le prochain), dans une semaine. À 9 h.
    public static func dueChoices(now: Date, calendar: Calendar) -> [(key: String, date: Date)] {
        func at9(_ date: Date) -> Date { calendar.date(bySettingHour: 9, minute: 0, second: 0, of: date) ?? date }
        func next(weekday: Int) -> Date {
            calendar.nextDate(after: now, matching: DateComponents(weekday: weekday), matchingPolicy: .nextTime) ?? now
        }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        let week = calendar.date(byAdding: .day, value: 7, to: now) ?? now
        return [("tomorrow", at9(tomorrow)), ("friday", at9(next(weekday: 6))), ("monday", at9(next(weekday: 2))), ("week", at9(week))]
    }
}
