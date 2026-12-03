import Foundation
import Testing
@testable import MAiLSCore

/// Entrées piégées relevées par l'audit : ni plantage, ni mémoire ou temps démesurés.
@Suite struct HostileInputTests {
    @Test(arguments: ["Mon, 1 Jan 999999999999 00:00:00 +0000", "1 Jan 9223372036854775807 00:00:00 +0000", "1 Jan -5000000000 00:00:00 Z"])
    func absurdDates(_ text: String) {
        #expect(HeaderParser.parseDate(text) == nil)
    }

    @Test(.timeLimit(.minutes(1))) func unclosedLinks() {
        let html = String(repeating: "<a href=\"https://exemple.fr\">", count: 25_000) + String(repeating: "mot ", count: 10_000)
        #expect(!HTMLText.convert(html).text.isEmpty)
    }

    @Test(.timeLimit(.minutes(1))) func unclosedEncodedWords() {
        let subject = "Subject: " + String(repeating: "=?a?B?x", count: 150_000) + "\r\n\r\n"
        #expect(!HeaderParser.parse(Array(subject.utf8)).subject.isEmpty)
    }

    @Test func endlessMultipart() {
        let body = Array(String(repeating: "--b\n", count: 200_000).utf8)
        #expect(MIMEParser.splitMultipart(body[...], boundary: "b").count <= MIMEParser.maxParts)
    }

    @Test func privateAddresses() {
        for address in ["127.0.0.1", "10.1.2.3", "192.168.1.1", "172.20.0.1", "169.254.1.1", "::1", "fe80::1", "fd00::2", "::ffff:192.168.0.1"] {
            #expect(Unsubscribe.isPrivateAddress(address), "\(address)")
        }
        for address in ["93.184.216.34", "172.32.0.1", "2606:2800:220:1::1"] { #expect(!Unsubscribe.isPrivateAddress(address)) }
    }

    @Test(arguments: ["x.webarchive", "serveur.afploc", "a.jnlp", "lib.dylib"])
    func moreDangerousTypes(_ name: String) {
        #expect(AttachmentKind(filename: name).canRunCode)
    }
}
