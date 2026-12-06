import Foundation
import Testing
@testable import MAiLSCore

@Suite("Outils de rédaction")
struct ComposeToolsTests {
    let text = "Le tournage commence jeudi. Le matériel arrive Jeudi matin ; jeudis libres, (jeudi) ok."

    @Test func chercherSansCasseEtMotEntier() {
        #expect(TextSearch.ranges(of: "jeudi", in: text).count == 4)
        #expect(TextSearch.ranges(of: "jeudi", in: text, options: .init(caseSensitive: true)).count == 3)
        #expect(TextSearch.ranges(of: "jeudi", in: text, options: .init(wholeWord: true)).count == 3)
        #expect(TextSearch.ranges(of: "", in: text).isEmpty)
        #expect(TextSearch.ranges(of: "a.b", in: "axb a.b").count == 1)
    }

    @Test func remplacer() {
        let one = TextSearch.ranges(of: "jeudi", in: text)[0]
        #expect(TextSearch.replacing(one, with: "vendredi", in: text).hasPrefix("Le tournage commence vendredi."))
        let all = TextSearch.replacingAll("jeudi", with: "$1 vendredi", in: text, options: .init(wholeWord: true))
        #expect(all.count == 3)
        #expect(all.text.contains("$1 vendredi matin"))
        #expect(all.text.contains("jeudis libres"))
    }

    let people = [
        ContactCandidate(name: "Julie Roux", email: "julie.roux@exemple.fr", label: "Domicile", source: .contacts),
        ContactCandidate(name: "Julie Roux", email: "j.roux@atelier-exemple.com", label: "Travail", source: .contacts),
        ContactCandidate(name: "Julien Bernard", email: "julien.bernard@exemple.org", source: .contacts),
        ContactCandidate(name: "Agence Jules", email: "contact@agence-jules.fr", source: .exchanged),
        ContactCandidate(name: "Hélène Durand", email: "h.durand@exemple.fr", organization: "Studio Lumière", source: .contacts),
        ContactCandidate(name: nil, email: "julie.roux@exemple.fr", source: .exchanged),
    ]

    @Test func suggestionsClasseesEtSansDoublon() {
        let found = ContactSuggest.suggestions(for: "jul", in: people)
        #expect(found.map(\.email) == ["j.roux@atelier-exemple.com", "julie.roux@exemple.fr", "julien.bernard@exemple.org", "contact@agence-jules.fr"])
        #expect(found.first { $0.email == "julie.roux@exemple.fr" }?.source == .contacts)
    }

    @Test func suggestionsAccentsSocieteEtExclusions() {
        #expect(ContactSuggest.suggestions(for: "hel", in: people).first?.email == "h.durand@exemple.fr")
        #expect(ContactSuggest.suggestions(for: "lumi", in: people).first?.email == "h.durand@exemple.fr")
        #expect(ContactSuggest.suggestions(for: "j", in: people).isEmpty)
        #expect(!ContactSuggest.suggestions(for: "jul", in: people, excluding: ["JULIE.ROUX@exemple.fr"]).contains { $0.email == "julie.roux@exemple.fr" })
    }

    @Test func formeDeLAdresse() {
        #expect(people[0].formatted == "Julie Roux <julie.roux@exemple.fr>")
        #expect(ContactCandidate(name: "Roux, Julie", email: "a@b.fr", source: .contacts).formatted == "\"Roux, Julie\" <a@b.fr>")
        #expect(Draft.addresses(people[0].formatted).valid.first?.email == "julie.roux@exemple.fr")
    }
}
