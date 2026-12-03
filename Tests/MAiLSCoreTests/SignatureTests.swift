import AppKit
import ImageIO
import XCTest
@testable import MAiLSCore

final class SignatureTests: XCTestCase {
    /// Export : page autonome, une image par pièce jointe, nom de fichier sans séparateur.
    func testExportFiles() {
        var content = MailSignature.Content()
        content.recipe.layout = .console
        content.profile.name = "Camille Moreau"
        let rendered = SignatureRenderer.render(content, assets: .init())
        let document = SignatureExport.document(rendered)
        XCTAssertTrue(document.contains("<meta charset=\"utf-8\">"))
        XCTAssertFalse(document.contains("cid:"))
        let images = SignatureExport.images(rendered)
        XCTAssertEqual(images.count, rendered.attachments.count)
        XCTAssertEqual(Set(images.map(\.name)).count, images.count)
        XCTAssertTrue(images.allSatisfy { !$0.name.contains("/") && !$0.name.contains("@") })
        XCTAssertEqual(SignatureExport.fileName("  A/B: c. "), "A B  c")
        XCTAssertEqual(SignatureExport.fileName("..."), "signature")
    }

    /// Aperçu d'écriture : le papier de la signature quand elle le peint, blanc sinon.
    func testPreviewPaperFollowsPaintedBackground() {
        var content = MailSignature.Content()
        content.recipe.layout = .vitrine
        XCTAssertEqual(SignatureRenderer.previewPaper(content), "#ffffff")
        content.recipe.layout = .console
        XCTAssertEqual(SignatureRenderer.previewPaper(content), "#0f1720")
        content.recipe.paper = "#14171d"
        XCTAssertEqual(SignatureRenderer.previewPaper(content), "#14171d")
    }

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

    func testEveryShapeKeepsItsRatio() throws {
        let photo = try XCTUnwrap(SignatureImages.png(width: 400, height: 300) { NSColor.red.setFill(); $0.fill() })
        for shape in PhotoShape.allCases {
            var crop = PhotoCrop()
            crop.shape = shape
            let rect = SignatureImages.cropRect(imageWidth: 400, imageHeight: 300, crop: crop)
            XCTAssertEqual(rect.width / rect.height, shape.aspect, accuracy: 0.001, "\(shape)")
            let data = try XCTUnwrap(SignatureImages.photo(photo, crop: crop, width: 100, height: Int((100 / shape.aspect).rounded()), ringColor: "#000000"))
            let rep = try XCTUnwrap(NSBitmapImageRep(data: data))
            XCTAssertEqual(Double(rep.pixelsWide) / Double(rep.pixelsHigh), shape.aspect, accuracy: 0.01, "\(shape)")
        }
    }

    func testAnimatedModelsStartAndEndComplete() throws {
        let real = ProcessInfo.processInfo.environment["MAILS_DUMP"].flatMap { try? Data(contentsOf: URL(fileURLWithPath: $0 + "/portrait.jpg")) }
        let source = real ?? photo
        for layout in SignatureLayout.allCases where layout.canAnimate {
            var content = sample(layout)
            content.crop.shape = layout.defaultShape
            let out = SignatureRenderer.render(content, assets: .init(photo: source))
            let gifs = out.attachments.filter { $0.mimeType == "image/gif" }
            XCTAssertEqual(gifs.count, 1, "\(layout)")
            let image = try XCTUnwrap(gifs.first.flatMap { CGImageSourceCreateWithData($0.png as CFData, nil) })
            let count = CGImageSourceGetCount(image)
            XCTAssertGreaterThan(count, 1)
            XCTAssertTrue(out.selfContainedHTML.contains("data:image/gif"))
            print("poids \(layout.rawValue) : \((gifs.first?.png.count ?? 0) / 1024) Ko, \(count) images")
            content.recipe.animated = false
            XCTAssertTrue(SignatureRenderer.render(content, assets: .init(photo: source)).attachments.allSatisfy { $0.mimeType == "image/png" })
        }
        XCTAssertFalse(sample(.vitrine).recipe.isAnimated)
    }

    func testFlickrAndCardPadding() {
        XCTAssertEqual(SocialNetwork.detect("flickr.com/photos/camille"), .flickr)
        XCTAssertNotNil(SignatureIcon(glyph: "flickr", size: 21, color: "#ffffff").png())
        var content = sample(.nuit)
        let before = SignatureRenderer.render(content, assets: .init()).html
        content.recipe.cardPadding = 10
        let after = SignatureRenderer.render(content, assets: .init()).html
        XCTAssertTrue(before.contains("padding:14px 0"))
        XCTAssertTrue(after.contains("padding:24px 0"))
    }

    func testAccentChangesEveryTemplate() {
        for layout in SignatureLayout.allCases {
            var content = sample(layout)
            content.crop.ring = true
            content.recipe.animated = false
            let before = SignatureRenderer.render(content, assets: .init(photo: photo))
            content.recipe.accent = "#ff00ee"
            let after = SignatureRenderer.render(content, assets: .init(photo: photo))
            XCTAssertNotEqual(before, after, "\(layout) ignore la couleur d'accent")
        }
        var night = sample(.nuit)
        XCTAssertEqual(night.recipe.shownAccent, night.recipe.secondary)
        night.recipe.accent = "#0a84ff"
        XCTAssertTrue(SignatureRenderer.render(night, assets: .init()).html.contains("color:#0a84ff"))
    }

    func testScriptTemplatesAvoidRunsOfCapitals() {
        for layout in [SignatureLayout.manuscrite, .paraphe] {
            var content = sample(layout)
            content.profile.name = "Camille DE LA TOUR"
            let out = SignatureRenderer.render(content, assets: .init())
            XCTAssertTrue(out.html.contains("alt=\"Camille De La Tour\""), "\(layout)")
        }
        XCTAssertNotNil(NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: "SignPainter"]), size: 20))
    }

    func testElementSettings() {
        var content = sample(.vitrine)
        content.recipe.nameFont = "Futura"
        content.recipe.contactFont = "Verdana"
        content.recipe.ink = "#102030"
        var out = SignatureRenderer.render(content, assets: .init())
        XCTAssertTrue(out.attachments.contains { $0.contentID.hasPrefix("t-name") }, "une police du Mac part en image")
        XCTAssertTrue(out.html.contains("Verdana"))
        XCTAssertTrue(out.html.contains("#102030"))
        XCTAssertFalse(out.html.contains("mails-el:"))
        out = SignatureRenderer.render(content, assets: .init(), marks: true, selected: .contact)
        XCTAssertTrue(out.html.contains("mails-el:contact"))
        XCTAssertFalse(out.html.contains("mailto:"), "pas de liens imbriqués dans l'aperçu")
    }

    func testOldRecipeStillDecodes() throws {
        let json = ##"{"layout":"nuit","accent":"#12355b","secondary":"#e0a43b","serif":false,"iconStyle":"round"}"##
        let recipe = try JSONDecoder().decode(StyleRecipe.self, from: Data(json.utf8))
        XCTAssertEqual(recipe.layout, .nuit)
        XCTAssertNil(recipe.nameFont)
    }

    func testDumpGallery() throws {
        guard let path = ProcessInfo.processInfo.environment["MAILS_DUMP"] else { throw XCTSkip("Rendu à regarder, sur demande") }
        let photo = try Data(contentsOf: URL(fileURLWithPath: path + "/portrait.jpg"))
        var page = "<!doctype html><meta charset=utf-8><body style=\"margin:8px;background:#999;display:grid;grid-template-columns:580px 580px;gap:8px;align-items:start\">"
        for layout in SignatureLayout.allCases {
            var content = sample(layout)
            content.crop.shape = layout.defaultShape
            content.profile.networks.append(SocialLink(network: .flickr, url: "flickr.com/camille"))
            content.profile.name = ProcessInfo.processInfo.environment["MAILS_NAME"] ?? content.profile.name
            page += "<div style=\"background:#fff;padding:12px;overflow:hidden\"><b>\(layout.rawValue)</b>\(SignatureRenderer.render(content, assets: .init(photo: photo)).selfContainedHTML)</div>"
        }
        try page.write(toFile: path + "/gallery.html", atomically: true, encoding: .utf8)
    }
}
