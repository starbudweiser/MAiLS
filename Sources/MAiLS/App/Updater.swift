// MAiLS — mise à jour depuis les releases GitHub (modèle : mBACKUP/Updater.swift).
// L'appli est dans le bac à sable : elle ne peut pas se remplacer elle-même. Elle télécharge la nouvelle version,
// vérifie sa signature Developer ID, la dépose dans Téléchargements et l'indique dans le Finder.
import AppKit
import Foundation
import MAiLSCore
import Observation

@MainActor
@Observable
final class Updater {
    static let shared = Updater()

    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(version: String)
        case downloading
        case ready(version: String)
        case failed(String)
    }

    static let repo = "starbudweiser/MAiLS"
    static let teamID = "35KLMK53PN"  // seule signature acceptée
    private static let interval: TimeInterval = 24 * 3600

    private(set) var state: State = .idle
    private var release: ReleaseInfo?

    var currentVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
    var autoCheck: Bool {
        get { UserDefaults.standard.object(forKey: "autoUpdate") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "autoUpdate") }
    }

    /// Au lancement : une recherche par jour au plus, si elle est permise.
    func checkIfDue() {
        let last = UserDefaults.standard.object(forKey: "updateLastCheck") as? Date ?? .distantPast
        guard autoCheck, state == .idle, Date().timeIntervalSince(last) > Self.interval else { return }
        Task { await check() }
    }

    func check() async {
        switch state { case .checking, .downloading: return; default: break }
        state = .checking
        do {
            var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest")!)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.timeoutInterval = 20
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200, let info = ReleaseInfo.parse(data) else { throw UpdateError.noRelease }
            UserDefaults.standard.set(Date(), forKey: "updateLastCheck")
            if ReleaseInfo.isNewer(info.version, than: currentVersion) {
                release = info
                state = .available(version: info.version)
            } else {
                state = .upToDate
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Télécharge, vérifie, dépose dans Téléchargements et montre la nouvelle appli dans le Finder.
    func download() async {
        guard case .available(let version) = state, let url = release?.assetURL else { return }
        state = .downloading
        guard let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else {
            state = .failed(UpdateError.download.localizedDescription); return
        }
        let dest = downloads.appendingPathComponent("MAiLS \(version).app")
        // Déjà téléchargée (clic répété, recherche du lendemain) : la montrer au lieu de la remplacer, ce que
        // macOS refuse souvent sur une appli déjà signée et mise en quarantaine.
        if FileManager.default.fileExists(atPath: dest.path), (try? await verify(dest, expecting: version)) != nil {
            NSWorkspace.shared.activateFileViewerSelecting([dest])
            state = .ready(version: version)
            return
        }
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("MAiLS-update-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: work) }
        do {
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            let (tmp, resp) = try await URLSession.shared.download(from: url)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.download }
            let zip = work.appendingPathComponent("update.zip")
            try FileManager.default.moveItem(at: tmp, to: zip)
            let out = work.appendingPathComponent("out")
            try await Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, out.path])
            let app = out.appendingPathComponent("MAiLS.app")
            try await verify(app, expecting: version)
            let target = Self.freeName(dest)
            try await Self.run("/usr/bin/ditto", [app.path, target.path])
            NSWorkspace.shared.activateFileViewerSelecting([target])
            state = .ready(version: version)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    enum UpdateError: LocalizedError {
        case noRelease, download, badSignature, badVersion
        var errorDescription: String? {
            switch self {
            case .noRelease: return L("upd.err.none")
            case .download: return L("upd.err.download")
            case .badSignature: return L("upd.err.signature")
            case .badVersion: return L("upd.err.version")
            }
        }
    }

    /// La nouvelle appli doit être valide, signée par la même équipe, du même identifiant, et de la version annoncée.
    private func verify(_ app: URL, expecting version: String) async throws {
        // Exigence vérifiée par macOS : certificat Apple de la même équipe. Chercher l'équipe dans la sortie de
        // `codesign -dv` se contournait avec une signature ad hoc portant ce texte comme identifiant.
        let requirement = "anchor apple generic and certificate leaf[subject.OU] = \"\(Self.teamID)\""
        try await Self.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", "-R=" + requirement, app.path])
        guard let plist = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              plist["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
              let v = plist["CFBundleShortVersionString"] as? String, v == version,
              ReleaseInfo.isNewer(v, than: currentVersion) else { throw UpdateError.badVersion }
    }

    /// Retire une copie abîmée à cet endroit ; si macOS refuse, prend « MAiLS x.y.z (2).app », « (3) »…
    private static func freeName(_ dest: URL) -> URL {
        let fm = FileManager.default
        if fm.fileExists(atPath: dest.path) { try? fm.removeItem(at: dest) }
        guard fm.fileExists(atPath: dest.path) else { return dest }
        let base = dest.deletingPathExtension().lastPathComponent, dir = dest.deletingLastPathComponent()
        for n in 2...99 {
            let candidate = dir.appendingPathComponent("\(base) (\(n)).app")
            if !fm.fileExists(atPath: candidate.path) { return candidate }
        }
        return dir.appendingPathComponent("\(base) \(UUID().uuidString.prefix(6)).app")
    }

    @discardableResult
    private static func run(_ exe: String, _ args: [String]) async throws -> String {
        try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global().async {
                let p = Process(), pipe = Pipe()
                p.executableURL = URL(fileURLWithPath: exe)
                p.arguments = args
                p.standardOutput = pipe
                p.standardError = pipe
                do { try p.run() } catch { cont.resume(throwing: error); return }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                if p.terminationStatus == 0 { cont.resume(returning: String(decoding: data, as: UTF8.self)) }
                else { cont.resume(throwing: exe.hasSuffix("codesign") ? UpdateError.badSignature : UpdateError.download) }
            }
        }
    }
}
