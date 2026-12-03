import Foundation
import Testing
@testable import MAiLSCore

@Suite struct UnsubscribeTests {
    @Test func methods() throws {
        let url = try #require(URL(string: "https://liste.exemple.fr/u?id=1"))
        #expect(Unsubscribe.method(target: url.absoluteString, oneClick: true) == .oneClick(url))
        #expect(Unsubscribe.method(target: url.absoluteString, oneClick: false) == .page(url))
        #expect(Unsubscribe.method(target: "http://liste.exemple.fr/u", oneClick: true) == nil)
        #expect(Unsubscribe.method(target: "javascript:alert(1)", oneClick: true) == nil)
        #expect(Unsubscribe.method(target: nil, oneClick: true) == nil)
        guard case .mail(let link) = Unsubscribe.method(target: "mailto:stop@exemple.fr?subject=stop", oneClick: false) else {
            Issue.record("mailto attendu"); return
        }
        #expect(link.to == ["stop@exemple.fr"] && link.subject == "stop")
    }

    @Test(arguments: ["https://127.0.0.1/u", "https://localhost/u", "https://routeur.local/u", "https://[::1]/u",
                      "https://intranet/u", "https://a:b@liste.exemple.fr/u"])
    func neverPostsToLocalHosts(_ target: String) {
        if case .oneClick = Unsubscribe.method(target: target, oneClick: true) { Issue.record("requête automatique vers \(target)") }
    }

    @Test func loopbackOnlyWhenAsked() {
        #expect(Unsubscribe.method(target: "http://127.0.0.1:9/u", oneClick: true) == nil)
        if case .oneClick = Unsubscribe.method(target: "http://127.0.0.1:9/u", oneClick: true, loopback: true) {} else {
            Issue.record("essai local refusé")
        }
    }

    @Test func requestFollowsRFC8058() throws {
        let request = Unsubscribe.request(try #require(URL(string: "https://liste.exemple.fr/u")))
        #expect(request.httpMethod == "POST")
        #expect(request.httpBody == Data("List-Unsubscribe=One-Click".utf8))
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
        #expect(!request.httpShouldHandleCookies)
    }

    @Test func trackerHosts() {
        let result = HTMLSanitizer.sanitize("""
            <img src="https://suivi.exemple.com/o.gif" width="1" height="1">
            <img src="https://suivi.exemple.com/p.gif" width="1">
            <img src="https://clics.exemple.fr/x" style="display: none">
            <img src="https://images.exemple.fr/photo.jpg" width="600">
            """)
        #expect(result.trackingPixels == 3)
        #expect(result.trackers == [Tracker(host: "suivi.exemple.com", hidden: false), Tracker(host: "clics.exemple.fr", hidden: true)])
        #expect(result.blockedRemote == 1)
    }

    @Test func notificationChoices() {
        var settings = NotificationSettings()
        #expect(!settings.wants(from: "claire@exemple.fr"))
        settings.enabled = true
        #expect(settings.wants(from: "claire@exemple.fr"))
        settings.audience = .chosen
        #expect(!settings.wants(from: "claire@exemple.fr"))
        let added = settings.choose(" Claire@Exemple.fr "), refused = !settings.choose("pas une adresse")
        #expect(added && refused)
        #expect(settings.wants(from: "CLAIRE@exemple.fr") && !settings.wants(from: nil))
    }
}
