import AppKit
import XCTest
@testable import MAiLSCore

final class SignatureTests: XCTestCase {
    private func sample(_ layout: SignatureLayout) -> MailSignature.Content {
        var content = MailSignature.Content()
        content.recipe = StyleRecipe(layout: layout)
        content.profile.name = "Camille <Moreau>"
        content.profile.jobTitle = "Directrice artistique"
        content.profile.company = "Atelier Nord"
        content.profile.mobile = "+33 6 00 00 00 00"
        content.profile.email = "camille@atelier-nord.example"
        content.profile.website = "atelier-nord.example"
        content.profile.networks = [SocialLink(network: .linkedin, url: "linkedin.com/in/camille"), SocialLink(network: .x, url: "javascript:alert(1)")]
        content.profile.banner.enabled = true
        content.profile.banner.title = "Portes ouvertes"
        return content
    }

    private var photo: Data {
        SignatureImages.png(width: 300, height: 400) { NSColor.red.setFill(); $0.fill() } ?? Data()
    }

    func testEveryLayoutRendersWithoutRemoteContent() {
        for layout in SignatureLayout.allCases {
            let out = SignatureRenderer.render(sample(layout), assets: .init(photo: photo))
            XCTAssertTrue(out.html.contains("&lt;Moreau&gt;"), "\(layout)")
            XCTAssertFalse(out.html.contains("javascript:"), "\(layout)")
            XCTAssertFalse(out.html.contains("src=\"http"), "\(layout)")
            for file in out.attachments { XCTAssertTrue(out.html.contains("cid:\(file.contentID)\""), "\(layout) \(file.contentID)") }
            XCTAssertFalse(out.selfContainedHTML.contains("cid:"), "\(layout)")
        }
    }

    func testPlainText() {
        let text = SignatureRenderer.plainText(sample(.vitrine).profile)
        XCTAssertTrue(text.hasPrefix("-- \n"))
        XCTAssertTrue(text.contains("LinkedIn : https://linkedin.com/in/camille"))
    }

    func testEveryGlyphRasterizes() {
        for glyph in ["phone", "mobile", "mail", "web", "place", "calendar"] + SocialNetwork.allCases.map(\.rawValue) {
            XCTAssertNotNil(SignatureIcon(glyph: glyph, size: 24, color: "#ffffff", background: "#12355b").png(), glyph)
        }
    }

    func testCropStaysInside() {
        var crop = PhotoCrop()
        crop.zoom = 2
        crop.centerX = 0
        crop.centerY = 1
        let rect = SignatureImages.cropRect(imageWidth: 400, imageHeight: 600, crop: crop)
        XCTAssertEqual(rect, CGRect(x: 0, y: 400, width: 200, height: 200))
    }

    func testExtraction() {
        let body = """
        Bonjour,
        Voici le document.

        --
        Camille Moreau
        Directrice artistique - ATELIER NORD
        12 rue des Arts 06000 NICE
        Tél. 04 93 00 00 00 / 06 00 00 00 00
        camille@atelier-nord.example
        www.atelier-nord.example
        linkedin.com/in/camille
        Pensez à l'environnement avant d'imprimer.
        """
        let found = SignatureExtractor.variants(in: [body, body, "Merci"])
        XCTAssertEqual(found.first?.count, 2)
        let values = found.first?.signature.values ?? [:]
        XCTAssertEqual(values[.name]?.text, "Camille Moreau")
        XCTAssertEqual(values[.jobTitle]?.text, "Directrice artistique")
        XCTAssertEqual(values[.company]?.text, "Atelier Nord")
        XCTAssertEqual(values[.phone]?.text, "04 93 00 00 00")
        XCTAssertEqual(values[.mobile]?.text, "06 00 00 00 00")
        XCTAssertEqual(values[.email]?.text, "camille@atelier-nord.example")
        XCTAssertEqual(values[.website]?.text, "www.atelier-nord.example")
        XCTAssertNotNil(values[.address])
        XCTAssertNotNil(values[.legal])
        XCTAssertEqual(found.first?.signature.networks.map(\.network), [.linkedin])
    }

    func testVCard() {
        let card = "BEGIN:VCARD\r\nFN:Camille Moreau\r\nORG:Atelier Nord;\r\nTEL;TYPE=CELL:+33600000000\r\nEMAIL:c@atelier.example\r\nEND:VCARD\r\n"
        let found = SignatureExtractor.read(file: Data(card.utf8), extension: "vcf")
        XCTAssertEqual(found?.values[.company]?.text, "Atelier Nord")
        XCTAssertEqual(found?.values[.mobile]?.text, "+33600000000")
    }

    func testLearningFromHTML() {
        let html = """
        <script>alert("#ff0000")</script><table><tr><td><img width="92" style="border-radius:50%" src="x"></td>
        <td style="font-family:Georgia,serif;color:#1f6f54">Hélène · h@rivage.example</td></tr>
        <tr><td><a href="https://linkedin.com/in/h" style="color:#1f6f54">in</a></td></tr></table>
        """
        let style = SignatureLearner.learn(html: html)
        XCTAssertEqual(style?.recipe.layout, .vitrine)
        XCTAssertEqual(style?.recipe.accent, "#1f6f54")
        XCTAssertEqual(style?.recipe.serif, true)
        XCTAssertEqual(style?.hasNetworks, true)
        XCTAssertEqual(SignatureLearner.candidates(in: html).count, 1)
        XCTAssertFalse(String(describing: style).contains("Hélène"))
    }

    func testStore() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("sig-\(UUID().uuidString).db").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        let store = try MailStore(path: path)
        let first = try await store.save(MailSignature(name: "A", content: sample(.vitrine)))
        let second = try await store.save(MailSignature(name: "B"))
        var all = try await store.signatures()
        XCTAssertEqual(all.map(\.isDefault), [true, false])
        XCTAssertEqual(all.first?.content, sample(.vitrine))
        try await store.setDefaultSignature(second)
        try await store.deleteSignature(second)
        all = try await store.signatures()
        XCTAssertEqual(all.map(\.id), [first])
        XCTAssertEqual(all.first?.isDefault, true)
        try await store.add(LearnedRecipe(name: "R", source: "html", recipe: StyleRecipe(layout: .nuit)))
        let recipes = try await store.learnedRecipes()
        XCTAssertEqual(recipes.first?.recipe.layout, .nuit)
    }

    func testAddressIsNotAPhoneNumber() {
        let found = SignatureExtractor.extract("""
        Camille (Pixel)
        Camille DE LA TOUR | Vidéographiste & Photographe
        12 Corniche des Pins ｜ Bat 113 - 06200 Nice - France
        Cell. +33 (0)6 00 00 00 00 | Home. +33 (0)4 93 00 00 00
        camille@pixel.example <mailto:camille@pixel.example> | www.pixel.example <https://www.pixel.example/>
        LinkedIn <https://linkedin.com/in/camille> | Instagram <https://instagram.com/camille>
        """)
        XCTAssertEqual(found.values[.address]?.text, "12 Corniche des Pins, Bat 113 - 06200 Nice - France")
        XCTAssertEqual(found.values[.mobile]?.text, "+33 (0)6 00 00 00 00")
        XCTAssertEqual(found.values[.phone]?.text, "+33 (0)4 93 00 00 00")
        XCTAssertEqual(found.values[.name]?.text, "Camille DE LA TOUR")
        XCTAssertEqual(found.values[.jobTitle]?.text, "Vidéographiste & Photographe")
        XCTAssertNil(found.values[.company])
        XCTAssertEqual(found.networks.map(\.url), ["https://linkedin.com/in/camille", "https://instagram.com/camille"])
    }
}
