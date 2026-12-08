import Foundation
import Testing
@testable import MAiLSCore

@Suite("Favoris d'Apple Mail")
struct AppleFavoritesTests {
    private func plist(_ favorites: [[String: Any]]) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: ["Favorites": favorites], format: .binary, options: 0)
    }

    @Test func seulsLesDossiersImapComptent() throws {
        let data = try plist([
            ["MailboxUidType": 100, "MailboxUidPersistentIdentifier": "Inbox"],
            ["MailboxUidType": 110, "MailboxUidPersistentIdentifier": "VIP Senders"],
            ["MailboxUidType": 0, "MailboxUidPersistentIdentifier": "imap://4DCA-UUID/EMPLOI/CAP%20EMPLOI"],
            ["MailboxUidType": 0, "MailboxUidPersistentIdentifier": "imap://4DCA-UUID/PRO/CLIENTS/Soci%C3%A9t%C3%A9"],
        ])
        #expect(try AppleMailFavorites.paths(data) == ["EMPLOI/CAP EMPLOI", "PRO/CLIENTS/Société"])
        #expect(throws: AppleMailFavorites.Failure.self) { try AppleMailFavorites.paths(Data("x".utf8)) }
    }

    @Test func correspondanceQuelQueSoitLeSeparateur() {
        let folders = [
            FolderSummary(id: 1, path: "EMPLOI/CAP EMPLOI", role: nil, uidValidity: nil, messageCount: 0, unreadCount: 0),
            FolderSummary(id: 2, path: "INBOX.Emploi.Candidatures", role: nil, uidValidity: nil, messageCount: 0, unreadCount: 0, delimiter: "."),
            FolderSummary(id: 3, path: "EMPLOI", role: nil, uidValidity: nil, messageCount: 0, unreadCount: 0),
        ]
        #expect(AppleMailFavorites.matches(["emploi/cap emploi", "INBOX/Emploi/Candidatures"], in: folders) == [1, 2])
    }
}
