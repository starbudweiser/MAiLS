import Foundation
import Testing
@testable import MAiLSCore

@Suite("Traduction de la mise en page")
struct HTMLTranslationTests {
    let html = """
        <html><head><title>Titre</title><style>p { color: red }</style></head>
        <body><!-- note --><p class="x">Hello&nbsp;world</p><td> 12,50 € </td>
        <a href="https://example.com/?a=1&amp;b=2">Click here</a><p>Hello world</p><script>var t = "Hello"</script></body></html>
        """

    @Test func texteVisibleSeulementUneFois() {
        #expect(HTMLTranslation.texts(in: html) == ["Hello world", "Click here"])
    }

    @Test func traductionGardeLaMiseEnPage() {
        let out = HTMLTranslation.apply(["Hello world": "Bonjour <le> monde", "Click here": "Cliquez ici"], to: html)
        #expect(out.contains(#"<p class="x">Bonjour &lt;le&gt; monde</p>"#))
        #expect(out.contains(#"<a href="https://example.com/?a=1&amp;b=2">Cliquez ici</a>"#))
        #expect(out.contains("<title>Titre</title>"))
        #expect(out.contains(#"var t = "Hello""#))
        #expect(out.contains("<!-- note -->"))
        #expect(out.contains("<td> 12,50 € </td>"))
    }

    @Test func sansTraductionRienNeChange() {
        #expect(HTMLTranslation.apply([:], to: html) == html)
    }
}
