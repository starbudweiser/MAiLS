import Foundation
import Testing
@testable import MAiLSCore

@Suite struct AttachmentTests {
    private let raw = Array("""
        Subject: x\r
        Content-Type: multipart/mixed; boundary=b\r
        \r
        --b\r
        Content-Type: text/plain\r
        \r
        Bonjour\r
        --b\r
        Content-Type: application/pdf; name="a.pdf"\r
        Content-Disposition: attachment; filename="a.pdf"\r
        Content-Transfer-Encoding: base64\r
        \r
        UERG\r
        --b\r
        Content-Type: text/plain\r
        Content-Disposition: attachment; filename="notes.txt"\r
        \r
        salut\r
        --b--\r
        """.utf8)

    @Test func extraction() {
        let first = MIMEParser.parse(raw, extract: 0), second = MIMEParser.parse(raw, extract: 1)
        #expect(first.extracted == Array("PDF".utf8))
        #expect(second.extracted == Array("salut".utf8))
        #expect(second.attachments.map(\.position) == [0, 1])
        #expect(MIMEParser.parse(raw).extracted == nil)
    }

    @Test(arguments: ["a.command", "A.APP", "facture.pdf.sh", "page.html", "x.dmg", "photo.jpg\u{200B}.pkg", "macro.docm", ".zshrc.sh"])
    func executables(_ name: String) {
        #expect(AttachmentKind(filename: name).canRunCode)
    }

    @Test func kinds() {
        #expect(AttachmentKind(filename: "a.JPG") == .image)
        #expect(AttachmentKind(filename: "a.pdf") == .pdf)
        #expect(AttachmentKind(filename: "a.xlsx") == .sheet)
        #expect(!AttachmentKind(filename: "sans extension").canRunCode)
    }

    @Test func safeNames() {
        #expect(AttachmentFile.safeName("../../etc/passwd") == "_.._etc_passwd")
        #expect(AttachmentFile.safeName("...") == "pièce-jointe")
        #expect(AttachmentFile.safeName("facture\u{202E}fdp.exe") == "facturefdp.exe")
        #expect(AttachmentFile.safeName(String(repeating: "é", count: 300) + ".pdf").utf8.count <= 200)
        let folder = URL(fileURLWithPath: "/tmp/x")
        let taken: Set<String> = ["a.pdf", "a 2.pdf"]
        #expect(AttachmentFile.freeURL(for: "a.pdf", in: folder) { taken.contains($0.lastPathComponent) }.lastPathComponent == "a 3.pdf")
    }

    @Test func listeDeLaBoite() async throws {
        let store = try MailStore(path: temporaryDatabasePath())
        let account = try await store.ensureAccount(label: "a", host: "h", port: 993, username: "u")
        let inbox = try await store.ensureFolder(accountID: account, path: "INBOX", role: "inbox")
        let trash = try await store.ensureFolder(accountID: account, path: "Trash", role: "trash")
        var headers = ParsedHeaders()
        headers.subject = "s"
        let message = { (uid: UInt32) in StoredMessage(uid: uid, flags: [], internalAt: Int64(uid), size: 1, headers: headers) }
        try await store.upsert([message(1), message(2)], folderID: inbox.id)
        try await store.upsert([message(3)], folderID: trash.id)
        #expect(try await store.uidsToScan(folderID: inbox.id) == [2, 1])
        let pdf = AttachmentMeta(name: "a.pdf", contentType: "application/pdf", size: 3)
        let photo = AttachmentMeta(name: "b.png", contentType: "image/png", size: 4)
        try await store.saveAttachments([2: [pdf, photo]], scanned: [2, 1], folderID: inbox.id)
        try await store.saveAttachments([3: [pdf]], scanned: [3], folderID: trash.id)
        #expect(try await store.uidsToScan(folderID: inbox.id).isEmpty)
        #expect(try await store.attachments().total == 2)  // la corbeille n'y est pas
        #expect(try await store.attachments(.images).entries.map(\.name) == ["b.png"])
        try await store.wipeFolderMessages(folderID: inbox.id)
        #expect(try await store.attachments().total == 0)
    }
}
