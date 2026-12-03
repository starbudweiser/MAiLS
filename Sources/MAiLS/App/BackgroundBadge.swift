import AppKit
import MAiLSCore
import Observation
import ServiceManagement
import UserNotifications
import os

private let log = Logger(subsystem: "fr.stephan.mails", category: "badge")

/// La pastille quand MAiLS est quittée (maquette `maquettes/module_fond.html`) : un agent de macOS relance ce même
/// programme sans interface, qui compte les non lus et passe le nombre au greffon de tuile du Dock.
@MainActor
@Observable
final class BackgroundBadge {
    static let shared = BackgroundBadge()
    /// Argument de l'agent (`Contents/Library/LaunchAgents`).
    static let argument = "--badge"
    static let intervals = [5, 15, 30]

    nonisolated private static let enabledKey = "badge.enabled", intervalKey = "badge.interval", lastKey = "badge.last"
    nonisolated private static var bundleID: String { Bundle.main.bundleIdentifier ?? "fr.stephan.mails" }

    private(set) var enabled = UserDefaults.standard.bool(forKey: BackgroundBadge.enabledKey)
    var interval = BackgroundBadge.savedInterval() {
        didSet { UserDefaults.standard.set(interval, forKey: Self.intervalKey) }
    }
    /// L'élément est désactivé dans Réglages Système.
    private(set) var needsApproval = false
    private(set) var error: String?
    /// macOS cache la pastille tant que les notifications de MAiLS (ou leur pastille) sont coupées.
    private(set) var badgeHidden = false

    nonisolated private static func savedInterval() -> Int {
        let value = UserDefaults.standard.integer(forKey: intervalKey)
        return [5, 15, 30].contains(value) ? value : 15
    }

    private var service: SMAppService { SMAppService.agent(plistName: Self.bundleID + ".badge.plist") }

    func setEnabled(_ on: Bool) {
        error = nil
        do {
            if on { try service.register() } else { try service.unregister() }
        } catch {
            // Désactivé dans Réglages Système : l'enregistrement échoue, l'état le dit.
            if on, service.status != .requiresApproval { self.error = error.localizedDescription; return }
        }
        enabled = on
        UserDefaults.standard.set(on, forKey: Self.enabledKey)
        if on { repeatCount() } else { Self.post("") }
        refresh()
        // Les trois ensemble : macOS ne pose la question qu'une fois, les alertes en ont besoin aussi.
        if on {
            Task {
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
                await checkBadgeAllowed()
            }
        }
    }

    /// Au lancement et à l'ouverture des réglages : l'état réel, et réinscription après un remplacement de l'appli.
    func refresh() {
        guard enabled else { needsApproval = false; badgeHidden = false; return }
        Task { await checkBadgeAllowed() }
        if service.status == .notRegistered || service.status == .notFound { try? service.register() }
        needsApproval = service.status == .requiresApproval
    }

    func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }

    private func checkBadgeAllowed() async {
        await Notifier.shared.refreshAuthorization()
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        badgeHidden = enabled && (settings.authorizationStatus == .denied || settings.badgeSetting == .disabled)
    }

    /// Appli ouverte : le greffon reçoit le même nombre, pour qu'il reste juste dès qu'on la quitte.
    @ObservationIgnored private var lastCount: Int?

    func repeatCount() {
        if let lastCount { appCounted(lastCount) }
    }

    func appCounted(_ unread: Int) {
        lastCount = unread
        if enabled { Self.post(unread > 0 ? String(unread) : "") }
    }

    nonisolated private static func post(_ text: String) {
        // En bac à sable, seule la chaîne `object` passe d'un processus à l'autre.
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name(bundleID + ".unread"), object: text, userInfo: nil, deliverImmediately: true)
    }

    // MARK: Sans interface

    /// Une passe de l'agent, puis le programme se termine. Aucune fenêtre, aucune icône dans le Dock.
    nonisolated static func runAgent() async {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: enabledKey) else { return }
        // MAiLS ouverte tient la pastille elle-même.
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        guard others.isEmpty else { return log.info("appli ouverte : rien à faire") }
        let now = Date().timeIntervalSince1970
        guard now - defaults.double(forKey: lastKey) >= Double(savedInterval() * 60 - 60) else { return }
        do {
            let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
                .appendingPathComponent("MAiLS", isDirectory: true)
            let store = try MailStore(path: base.appendingPathComponent("mails.db").path)
            let unread = try await UnreadCount.inboxes(try await store.accounts(), secrets: KeychainSecretStore(service: bundleID))
            post(unread > 0 ? String(unread) : "")
            defaults.set(now, forKey: lastKey)
            log.notice("pastille : \(unread) non lus")
        } catch {
            log.error("pastille : relève impossible (\(String(describing: error), privacy: .private))")
        }
    }
}
