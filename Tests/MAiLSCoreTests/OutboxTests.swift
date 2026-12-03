import Foundation
import Testing
@testable import MAiLSCore

@Suite struct OutboxTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func item(in seconds: TimeInterval, scheduled: Bool, state: OutboxItem.State = .waiting) -> OutboxItem {
        let message = OutgoingMessage(from: MailAddress(name: nil, email: "moi@exemple.fr"),
                                      to: [MailAddress(name: nil, email: "zoe@exemple.fr")], subject: "s", text: "t")
        var item = OutboxItem(accountKey: "k", draft: Draft(), draftKey: "new", message: message,
                              sendAt: now.addingTimeInterval(seconds), scheduled: scheduled)
        item.state = state
        return item
    }

    @Test func rienNePartToutSeulAuLancement() {
        #expect(item(in: 5, scheduled: false).reviewedAtLaunch(now: now).state == .missed)
        #expect(item(in: -5, scheduled: true).reviewedAtLaunch(now: now).state == .missed)
        #expect(item(in: 3600, scheduled: true).reviewedAtLaunch(now: now).state == .waiting)
        #expect(item(in: -5, scheduled: false, state: .sending).reviewedAtLaunch(now: now).state == .interrupted)
    }

    @Test func quandEnvoyer() {
        #expect(item(in: 3, scheduled: false).action(now: now) == .wait)
        #expect(item(in: -1, scheduled: false).action(now: now) == .send)
        #expect(item(in: -3600, scheduled: true).action(now: now) == .askAgain)
        #expect(item(in: -1, scheduled: false, state: .failed("x")).action(now: now) == .wait)
    }

    @Test func gardeSurDisque() throws {
        let store = OutboxStore(folder: URL(fileURLWithPath: NSTemporaryDirectory() + "outbox-\(UUID().uuidString)"))
        let later = item(in: 100, scheduled: true), soon = item(in: 10, scheduled: false)
        try store.save(later)
        try store.save(soon)
        #expect(store.load().map(\.id) == [soon.id, later.id])
        #expect(store.load().first?.message.subject == "s")
        try store.delete(soon.id)
        #expect(store.load().map(\.id) == [later.id])
    }

    @Test func heuresProposees() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Paris"))
        // Dimanche 6 décembre 2026, 22 h : plus de « ce soir », et « lundi » ne répète pas « demain ».
        let sunday = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 22)))
        let list = SendSchedule.presets(now: sunday, calendar: calendar)
        #expect(list.map(\.preset) == [.tomorrow, .monday])
        #expect(calendar.component(.day, from: list[1].date) == 14)
    }

    @Test func pieceJointeOubliee() {
        var draft = Draft()
        draft.body = "Voici le devis en pièce jointe."
        #expect(AttachmentReminder.seemsMissing(draft))
        draft.body = "Merci !\n\nClaire a écrit :\n> ci-joint le devis"
        draft.quoteHeader = "Claire a écrit :"
        #expect(!AttachmentReminder.seemsMissing(draft))
        draft.body = "See attached."
        draft.attachments = [OutgoingAttachment(filename: "a", mimeType: "text/plain", data: Data())]
        #expect(!AttachmentReminder.seemsMissing(draft))
    }
}
