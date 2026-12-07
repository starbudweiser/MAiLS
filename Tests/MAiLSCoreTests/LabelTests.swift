import Foundation
import Testing

@testable import MAiLSCore

@Suite("Étiquettes d'action et sons")
struct LabelTests {
    private func makeRig() async throws -> (MailStore, Int64, Int64) {
        let store = try MailStore(path: temporaryDatabasePath())
        let account = try await store.ensureAccount(label: "a", host: "h", port: 993, username: "u")
        let inbox = try await store.ensureFolder(accountID: account, path: "INBOX", role: "inbox").id
        let messages = (1...3).map { uid in
            StoredMessage(uid: UInt32(uid), flags: [], internalAt: Int64(uid), size: 1,
                          headers: HeaderParser.parse(Array("Subject: m\(uid)\r\nMessage-ID: <m\(uid)@x>\r\n\r\n".utf8)))
        }
        try await store.upsert(messages, folderID: inbox)
        try await store.setFolderState(folderID: inbox, uidValidity: 7, uidNext: 4, syncFloor: 1, now: 0)
        return (store, account, inbox)
    }

    @Test func couleursDAppleMail() {
        for label in FlagLabel.allCases {
            #expect(MessageFlags.seen.with(label: label).label == label)
            #expect(MessageFlags.seen.with(label: label).contains(.seen))
        }
        #expect(MessageFlags.flagged.label == .important)  // drapeau sans couleur : rouge
        #expect(FlagLabel.reply.flags == [.flagged, .colorBit2])  // bleu
        #expect(MessageFlags.flagged.with(label: nil).label == nil)
    }

    @Test func poseAnnulationEtEnvoi() async throws {
        let (store, account, inbox) = try await makeRig()
        let first = try await store.enqueue(.label(.pay), accountID: account, folderID: inbox, uids: [1], notBefore: Date().addingTimeInterval(60))
        #expect(try await store.labelCounts() == [.pay: 1])
        // Une seconde demande remplace la première ; annulée, on revient à l'état d'origine.
        let second = try await store.enqueue(.label(.reply), accountID: account, folderID: inbox, uids: [1], notBefore: Date().addingTimeInterval(60))
        #expect(try await store.pendingOpCount(accountID: account) == 1)
        #expect(try await store.cancelOps(first + second) == 1)
        #expect(try await store.labelCounts().isEmpty)
        try await store.enqueue(.label(.waiting), accountID: account, folderID: inbox, uids: [2])
        let ops = try await store.claimDueOps(accountID: account)
        #expect(ops.map(\.action) == [.label(.waiting)])
        try await store.failOps(ops.map(\.id))
        #expect(try await store.labelCounts().isEmpty)
    }

    @Test func boiteATraiterTrieeParEcheance() async throws {
        let (store, account, inbox) = try await makeRig()
        try await store.enqueue(.label(.reply), accountID: account, folderID: inbox, uids: [1, 2, 3])
        try await store.setDue(Date(timeIntervalSince1970: 500), messageIDs: ["m1@x"])
        try await store.setDue(Date(timeIntervalSince1970: 100), messageIDs: ["m2@x"])
        let rows = try await store.page(MessageQuery(box: .labeled(nil)), offset: 0, limit: 10)
        #expect(rows.map(\.uid) == [2, 1, 3])
        #expect(rows.first?.due == 100)
        #expect(try await store.count(MessageQuery(box: .labeled(.reply))) == 3)
        #expect(try await store.count(MessageQuery(box: .labeled(.pay))) == 0)
    }

    @Test func suggestions() {
        #expect(LabelSuggester.suggest(subject: "Facture n° 2026-118", text: "Bonjour, voici la facture.") == .pay)
        #expect(LabelSuggester.suggest(subject: "Reçu", text: "Votre facture a été payée, merci.") == nil)
        #expect(LabelSuggester.suggest(subject: "PR", text: "Salut,\nPeux-tu relire la PR avant vendredi ?\nMerci") == .reply)
        #expect(LabelSuggester.suggest(subject: "Newsletter", text: "Les nouveautés du mois.") == nil)
        #expect(LabelSuggester.suggest(subject: "Réunion", text: "On parlera de la facture du client.") == nil)
        #expect(LabelSuggester.suggest(subject: "Votre commande", text: "Facture jointe, montant : 49,90 €") == .pay)
    }

    @Test func sonsBienFormes() {
        for family in SoundFamily.allCases {
            for sound in UISound.allCases {
                let data = SoundSynth.wav(sound, family: family)
                #expect(data.prefix(4) == Data("RIFF".utf8))
                #expect(data.count > 2000 && data.count < 250_000)  // moins de 3 s
            }
        }
    }
}
