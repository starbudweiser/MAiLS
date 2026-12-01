import Testing

@testable import MAiLSCore

@Suite("Avatars et couleurs")
struct IdenticonTests {
    @Test func initiales() {
        #expect(Identicon.initials("Chloé Martin") == "CM")
        #expect(Identicon.initials("José Álvarez de la Torre") == "JÁ")
        #expect(Identicon.initials("PayPal") == "P")
        #expect(Identicon.initials("\"support\" <aide>") == "SA")
        #expect(Identicon.initials("  ") == "?")
    }

    @Test func couleurStableEtBornee() {
        let a = Identicon.colorIndex(for: "chloe@exemple.fr", count: 7)
        #expect(a == Identicon.colorIndex(for: "Chloe@Exemple.fr", count: 7))
        #expect((0..<7).contains(a))
        #expect(Identicon.colorIndex(for: "", count: 7) < 7)
        #expect(Identicon.colorIndex(for: "x", count: 0) == 0)
        #expect(Set((0..<40).map { Identicon.colorIndex(for: "personne\($0)@exemple.fr", count: 7) }).count > 3)
    }
}
