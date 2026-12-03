import Foundation
import Testing

/// Les quatre langues disent la même chose avec les mêmes clés : aucun texte manquant, vide ou au mauvais format.
@Suite struct LocalizationTests {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../..").standardized
    private static let languages = ["fr", "en", "es", "it"]

    private func strings(_ language: String, _ table: String = "Localizable") throws -> [String: String] {
        let url = Self.root.appendingPathComponent("Resources/\(language).lproj/\(table).strings")
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        return try #require(plist as? [String: String])
    }

    /// Les `%@`, `%d`… dans l'ordre des arguments.
    private func formats(_ text: String) -> [String] {
        let found = text.matches(of: #/%(?:(\d)\$)?(@|d|ld|lld|\.\d+f|f)/#)
        return found.enumerated()
            .map { index, match in (Int(match.output.1.map(String.init) ?? "") ?? index + 1, String(match.output.2)) }
            .sorted { $0.0 < $1.0 }.map(\.1)
    }

    @Test func memesClesEtMemesFormats() throws {
        let reference = try strings("fr")
        for language in Self.languages {
            let table = try strings(language)
            #expect(Set(table.keys) == Set(reference.keys), "\(language)")
            for (key, text) in table {
                #expect(!text.trimmingCharacters(in: .whitespaces).isEmpty, "\(language) \(key) vide")
                #expect(!text.unicodeScalars.contains { $0.properties.isEmojiPresentation }, "\(language) \(key) : émoji")
                if key.hasSuffix(".one") {
                    // Le singulier peut taire le nombre, jamais en demander plus que le pluriel.
                    let base = try #require(table[String(key.dropLast(4))], "\(language) \(key) sans pluriel")
                    #expect(formats(base).starts(with: formats(text)), "\(language) \(key)")
                } else {
                    #expect(formats(text) == formats(reference[key] ?? ""), "\(language) \(key)")
                }
            }
        }
    }

    @Test func textesDuSysteme() throws {
        let reference = Set(try strings("fr", "InfoPlist").keys)
        for language in Self.languages { #expect(Set(try strings(language, "InfoPlist").keys) == reference) }
    }

    @Test func chaqueCleDuCodeExiste() throws {
        let table = try strings("fr")
        let sources = Self.root.appendingPathComponent("Sources/MAiLS")
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var checked = 0
        for case let file as URL in files where file.pathExtension == "swift" {
            for match in try String(contentsOf: file, encoding: .utf8).matches(of: #/\bL\("([A-Za-z0-9_.]+)"[,)]/#) {
                let key = String(match.output.1)
                #expect(table[key] != nil, "\(file.lastPathComponent) : \(key)")
                checked += 1
            }
        }
        #expect(checked > 400)
    }

    /// Les familles de clés composées à l'exécution.
    @Test func clesComposees() throws {
        let table = try strings("fr")
        var keys: [String] = []
        for mode in ["flux", "people", "board"] {
            keys += ["mode.\(mode)", "mode.\(mode).purpose", "mode.\(mode).headline", "mode.\(mode).about"] + (1...3).map { "mode.\(mode).step\($0)" }
        }
        keys += ["answer", "read", "waiting", "done"].flatMap { ["board.lane.\($0)", "board.help.\($0)"] }
        keys += ["archived", "snoozed", "replied", "trashed"].map { "flux.pile.\($0)" }
        keys += ["archived", "snoozed", "trashed"].map { "flux.toast.\($0)" }
        keys += ["inbox", "sent", "drafts", "archive", "trash", "junk"].map { "folder.\($0)" }
        keys += ["general", "modes", "accounts", "sending", "filtering", "blocked", "sorting", "notifications", "agent"].map { "settings.tab.\($0)" }
        for target in ["appleMail", "gmail", "outlook", "thunderbird", "iphone", "files"] {
            keys += ["sig.export.\(target)", "sig.export.\(target).note", "sig.export.\(target).step1", "sig.export.\(target).step2"]
            if target != "files" { keys.append("sig.export.\(target).step3") }
        }
        for key in keys { #expect(table[key] != nil, "\(key)") }
    }
}
