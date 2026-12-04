import AppKit
import MAiLSCore
import SwiftUI

/// Réglages › Général : MAiLS comme application par défaut des liens « mailto: ».
struct DefaultClientRows: View {
    @State private var current: URL?
    @State private var failure: String?
    /// Erreur exacte rendue par macOS, montrée en bulle d'aide (et dans le journal) pour comprendre un refus.
    @State private var failureDetail: String?

    private var isDefault: Bool { current?.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(L("default.title"))
                    Text(branded: failure ?? (isDefault ? L("default.is")
                        : L("default.today", current.map { FileManager.default.displayName(atPath: $0.path) } ?? "—")))
                        .font(Theme.font(11)).foregroundStyle(failure == nil ? Theme.textMuted : Theme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                        .help(failureDetail ?? "")
                }
                Spacer(minLength: 12)
                if isDefault { Pill(text: "✓ " + Brand.name, color: Theme.success) }
                else if failure != nil, let mail = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.mail") {
                    // macOS refuse ce réglage aux applications du bac à sable : il se fait dans Mail.
                    Button(L("default.openMail")) {
                        NSWorkspace.shared.openApplication(at: mail, configuration: NSWorkspace.OpenConfiguration())
                    }
                    .buttonStyle(FlatButtonStyle())
                }
                else { Button(L("default.choose")) { choose() }.buttonStyle(FlatButtonStyle()) }
            }
            .padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 46)
            Rectangle().fill(Theme.separator).frame(height: 0.5)
            VStack(alignment: .leading, spacing: 1) {
                Text(L("default.nosend.title"))
                Text(L("default.nosend.detail")).font(Theme.font(11)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 46)
        }
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
    }

    private func refresh() {
        current = URL(string: "mailto:a@example.com").flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) }
    }

    /// macOS demande lui-même confirmation à l'utilisateur.
    private func choose() {
        failure = nil
        Task {
            do { try await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpenURLsWithScheme: "mailto") }
            catch {
                let ns = error as NSError
                failureDetail = "\(ns.domain) \(ns.code) : \(ns.localizedDescription) \(ns.userInfo)"
                failure = L("default.failed")
            }
            refresh()
        }
    }
}

/// Un lien « mailto: » reçu : l'adresse et l'objet, à copier ou à passer à Mail.
struct MailtoSheet: View {
    @Environment(AppModel.self) private var model
    let link: Mailto
    let url: URL

    var body: some View {
        SignatureSheet(title: L("mailto.title"), subtitle: L("mailto.subtitle"), width: 640, onClose: close) {
            VStack(spacing: 5) {
                line(L("reader.to"), link.to.joined(separator: ", "))
                if !link.cc.isEmpty { line(L("reader.cc"), link.cc.joined(separator: ", ")) }
                if !link.subject.isEmpty { line(L("mailto.subject"), link.subject) }
                if !link.body.isEmpty { line(L("mailto.body"), String(link.body.prefix(2000))) }
            }
            HStack(spacing: 8) {
                Button(L("mailto.copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(link.to.joined(separator: ", "), forType: .string)
                }
                .buttonStyle(FlatButtonStyle()).disabled(link.to.isEmpty)
                if let mail = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.mail") {
                    Button(L("mailto.apple")) {
                        NSWorkspace.shared.open([url], withApplicationAt: mail, configuration: NSWorkspace.OpenConfiguration())
                        close()
                    }
                    .buttonStyle(FlatButtonStyle())
                }
                Spacer()
                Button(L("mailto.close"), action: close).buttonStyle(FlatButtonStyle(kind: .primary)).keyboardShortcut(.cancelAction)
            }
            .padding(.top, 14)
        }
    }

    private func line(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label).font(Theme.font(11)).foregroundStyle(Theme.textMuted).frame(width: 60, alignment: .leading)
            Text(value).font(Theme.font(12.5)).foregroundStyle(Theme.textStrong).textSelection(.enabled).lineLimit(14)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .surface(Theme.card, radius: Theme.R.button)
    }

    private func close() { model.mailto = nil }
}
