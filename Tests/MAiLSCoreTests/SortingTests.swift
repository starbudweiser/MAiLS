import Foundation
import Testing
@testable import MAiLSCore

@Suite struct SortingTests {
    private func sample(_ sender: String, _ subject: String, list: String? = nil) -> SortSample {
        SortSample(sender: sender, listID: list, subject: subject)
    }

    @Test func featuresIgnorePublicDomains() {
        #expect(sample("Ana@gmail.com", "La facture de novembre").features == ["s:ana@gmail.com", "w:facture", "w:novembre"])
        #expect(sample("compta@atelier.example", "x").features.contains("d:atelier.example"))
    }

    @Test func learnsFromWhereTheUserFiles() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("sort-\(UUID().uuidString).db").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        let store = try MailStore(path: path)
        let account = try await store.ensureAccount(label: "a", host: "h", port: 993, username: "u")
        let bills = (0..<8).map { sample("compta@atelier.example", "Facture 2026-\($0)") }
        try await store.learn(folder: "Factures", accountID: account, samples: bills)
        try await store.learn(folder: "Clients", accountID: account, samples: [sample("chef@atelier.example", "Repérage"), sample("chef@atelier.example", "Planning")])
        // Un second apprentissage du même dossier ne double rien.
        try await store.learn(folder: "Factures", accountID: account, samples: bills)
        #expect(try await store.sortStats(accountID: account) == SortStats(messages: 10, folders: 2))

        let found = try await store.sortSuggestions(sample("compta@atelier.example", "Facture 2026-99"), accountID: account, allowed: ["Factures", "Clients"])
        #expect(found.first?.folder == "Factures")
        #expect(found.first?.reason == .sender(8))
        #expect((found.first?.confidence ?? 0) > 0.8)
        #expect(try await store.sortSuggestions(sample("compta@atelier.example", "Facture"), accountID: account, allowed: ["Clients"]).first?.folder == "Clients")
        #expect(try await store.sortSuggestions(sample("inconnu@ailleurs.example", "Bonjour"), accountID: account, allowed: ["Factures"]).isEmpty)

        let move = sample("nouveau@studio.example", "Devis tournage")
        try await store.learnMove(move, to: "Devis", accountID: account)
        try await store.learnMove(move, to: "Devis", accountID: account)
        #expect(try await store.sortSuggestions(move, accountID: account, allowed: ["Devis"]).first?.folder == "Devis")
        try await store.learnMove(move, to: "Devis", accountID: account, sign: -1)
        try await store.learnMove(move, to: "Devis", accountID: account, sign: -1)
        #expect(try await store.sortSuggestions(move, accountID: account, allowed: ["Devis"]).isEmpty)
        try await store.forgetSorting(accountID: account)
        #expect(try await store.sortStats(accountID: account) == SortStats())
    }

    @Test func listHeaderIsRead() {
        let headers = HeaderParser.parse(Array("List-ID: Annonces <annonces.club.example>\r\nSubject: x\r\n\r\n".utf8))
        #expect(headers.listID == "annonces.club.example")
    }
}
