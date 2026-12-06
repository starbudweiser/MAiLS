import AppKit
import MAiLSCore
import Observation

/// Réglages › Sons (maquette `maquettes/priorites_sons.html`) : Feutre par défaut.
@MainActor @Observable
final class SoundPrefs {
    static let shared = SoundPrefs()
    private let defaults = UserDefaults.standard

    var enabled: Bool { didSet { defaults.set(enabled, forKey: "sounds.enabled") } }
    var family: SoundFamily { didSet { defaults.set(family.rawValue, forKey: "sounds.family"); Sounds.cache = [:] } }
    var volume: Double { didSet { defaults.set(volume, forKey: "sounds.volume") } }
    private var off: Set<String> { didSet { defaults.set(Array(off), forKey: "sounds.off") } }

    private init() {
        enabled = defaults.object(forKey: "sounds.enabled") as? Bool ?? true
        family = SoundFamily(rawValue: defaults.string(forKey: "sounds.family") ?? "") ?? .felt
        volume = defaults.object(forKey: "sounds.volume") as? Double ?? 0.6
        off = Set(defaults.stringArray(forKey: "sounds.off") ?? [])
    }

    func isOn(_ group: UISound.Group) -> Bool { !off.contains(group.rawValue) }
    func set(_ group: UISound.Group, _ on: Bool) {
        if on { off.remove(group.rawValue) } else { off.insert(group.rawValue) }
    }
}

@MainActor
enum Sounds {
    static var cache: [UISound: NSSound] = [:]
    private static var last = Date.distantPast

    /// Joue un son de l'interface, si les réglages (de MAiLS et de macOS) le permettent. Pas de rafale : un son toutes les 120 ms au plus.
    static func play(_ sound: UISound, force: Bool = false) {
        let prefs = SoundPrefs.shared
        if !force {
            guard prefs.enabled, prefs.isOn(sound.group), systemAllows else { return }
            if sound == .receive, NSApp.isActive { return }
            guard Date().timeIntervalSince(last) > 0.12 else { return }
        }
        last = Date()
        let player = cache[sound] ?? NSSound(data: SoundSynth.wav(sound, family: prefs.family))
        guard let player else { return }
        cache[sound] = player
        player.stop()
        player.volume = Float(prefs.volume)
        player.play()
    }

    /// Réglages système › Son › « Lire les effets sonores de l'interface ».
    private static var systemAllows: Bool {
        UserDefaults.standard.object(forKey: "com.apple.sound.uiaudio.enabled") as? Bool ?? true
    }
}
