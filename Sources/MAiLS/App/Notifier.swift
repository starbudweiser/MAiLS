import AppKit
import MAiLSCore
import Observation
import UserNotifications

/// Alertes d'arrivée de macOS. Elles ne marchent que tant que MAiLS tourne, fenêtre fermée comprise.
@MainActor
@Observable
final class Notifier: NSObject {
    static let shared = Notifier()

    private static let key = "notifications"
    private static let category = "mail"

    var settings: NotificationSettings = Notifier.load() {
        didSet {
            if let data = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(data, forKey: Self.key) }
        }
    }
    /// Ce que macOS autorise pour MAiLS, montré dans les réglages.
    enum Permission { case unknown, notAsked, allowed, incomplete }
    var permission = Permission.unknown

    @ObservationIgnored weak var model: AppModel?
    /// Rouvre la fenêtre principale (fourni par la vue).
    @ObservationIgnored var openMain: (() -> Void)?
    /// Seul ce qui arrive après ce moment est annoncé.
    @ObservationIgnored private var since = Int64(Date().timeIntervalSince1970) - 60
    @ObservationIgnored private var announced = Set<String>()
    @ObservationIgnored private var waiting: (folderID: Int64, uid: UInt32, action: String)?

    private static func load() -> NotificationSettings {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(NotificationSettings.self, from: $0) }
            ?? NotificationSettings()
    }

    /// À appeler avant la fin du lancement, pour recevoir le clic qui a ouvert l'appli.
    func install() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories([UNNotificationCategory(
            identifier: Self.category,
            actions: [
                UNNotificationAction(identifier: "archive", title: L("action.archive")),
                UNNotificationAction(identifier: "read", title: L("action.markRead")),
                UNNotificationAction(identifier: "reply", title: L("compose.reply"), options: .foreground),
            ],
            intentIdentifiers: [])])
    }

    func setEnabled(_ on: Bool) {
        settings.enabled = on
        guard on else { return }
        since = Int64(Date().timeIntervalSince1970)
        Task { await requestPermission() }
    }

    /// `.badge` aussi : sans lui, macOS retirerait la pastille des non lus du Dock.
    private func requestPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        await refreshAuthorization()
    }

    /// Bouton des réglages : macOS ne pose sa question qu'une fois, ensuite tout se passe dans Réglages Système.
    func activate() {
        if permission == .notAsked {
            Task { await requestPermission() }
        } else {
            Self.openSystemSettings()
        }
    }

    static func openSystemSettings() {
        let id = Bundle.main.bundleIdentifier ?? "fr.stephan.mails"
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=" + id) {
            NSWorkspace.shared.open(url)
        }
    }

    func refreshAuthorization() async {
        let current = await UNUserNotificationCenter.current().notificationSettings()
        switch current.authorizationStatus {
        case .notDetermined: permission = .notAsked
        case .denied: permission = .incomplete
        default: permission = current.alertSetting == .disabled || current.badgeSetting == .disabled ? .incomplete : .allowed
        }
    }

    func check(accountID: Int64) async {
        guard let model, let found = try? await model.store.incoming(accountID: accountID, since: since) else { return }
        var arrived = false
        defer { if arrived { Sounds.play(.receive) } }
        for mail in found.reversed() {
            let id = "\(mail.folderID):\(mail.uid)"
            guard announced.insert(id).inserted else { continue }
            arrived = true
            guard settings.enabled, settings.wants(from: mail.fromEmail) else { continue }
            let content = UNMutableNotificationContent()
            if settings.content == .nothing {
                content.title = L("notify.anonymous")
            } else {
                content.title = mail.fromName ?? mail.fromEmail ?? "?"
                content.subtitle = mail.subject
                if settings.content == .preview { content.body = await model.preview(folderID: mail.folderID, uid: mail.uid) }
            }
            if settings.sound { content.sound = .default }
            content.categoryIdentifier = Self.category
            content.userInfo = ["folder": mail.folderID, "uid": Int64(mail.uid)]
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
        }
    }

    /// Le modèle est prêt : le clic qui attendait est traité.
    func attach(_ model: AppModel) {
        self.model = model
        guard let pending = waiting else { return }
        waiting = nil
        handle(folderID: pending.folderID, uid: pending.uid, action: pending.action)
    }

    private func handle(folderID: Int64, uid: UInt32, action: String) {
        guard let model else {
            waiting = (folderID, uid, action)
            return
        }
        switch action {
        case "archive", "read":
            Task { await model.performFromNotification(archive: action == "archive", folderID: folderID, uid: uid) }
        default:
            openMain?()
            NSApp.activate()  // l'utilisateur vient de cliquer l'alerte
            Task { await model.showFromNotification(folderID: folderID, uid: uid, reply: action == "reply") }
        }
    }
}

extension Notifier: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard let folderID = (info["folder"] as? NSNumber)?.int64Value, let uid = (info["uid"] as? NSNumber)?.uint32Value else { return }
        let action = response.actionIdentifier
        guard action != UNNotificationDismissActionIdentifier else { return }
        await handle(folderID: folderID, uid: uid, action: action)
    }
}

extension AppModel {
    private func folderSummary(_ id: Int64) -> FolderSummary? {
        foldersByAccount.values.lazy.flatMap { $0 }.first { $0.id == id }
    }

    /// Premières lignes du message, pour l'alerte. Lecture seule : le message reste non lu.
    func preview(folderID: Int64, uid: UInt32) async -> String {
        guard let folder = folderSummary(folderID), let session = accountID(ofFolder: folderID).flatMap({ sessions[$0] }),
              let bytes = try? await session.messageBytes(
                  folderID: folderID, folderPath: folder.path, uidValidity: folder.uidValidity ?? 0, uid: uid)
        else { return "" }
        return await Task.detached(priority: .utility) {
            String(ReadableMessage.make(from: bytes).readingText.split(whereSeparator: \.isNewline).joined(separator: " ").prefix(140))
        }.value
    }

    func performFromNotification(archive: Bool, folderID: Int64, uid: UInt32) async {
        guard let owner = accountID(ofFolder: folderID), let session = sessions[owner] else { return }
        var action = MailAction.seen(true)
        if archive {
            guard let target = foldersByAccount[owner]?.first(where: { $0.role == "archive" }) else { return }
            action = .move(to: target.path)
        }
        _ = try? await session.perform(action, folderID: folderID, uids: [uid])
    }

    func showFromNotification(folderID: Int64, uid: UInt32, reply: Bool) async {
        guard accountID(ofFolder: folderID) != nil else { return }
        closeSignatures()
        selectFolder(folderID)
        let page = (try? await store.page(MessageQuery(folderID: folderID), offset: 0, limit: 200)) ?? []
        guard var summary = page.first(where: { $0.uid == uid }) else { return }
        summary.folderID = folderID
        open(summary)
        guard reply else { return }
        for _ in 0..<100 {  // le message se charge : dix secondes au plus
            if readerIsReady { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        if selectedUID == uid { answer(.reply) }
    }
}
