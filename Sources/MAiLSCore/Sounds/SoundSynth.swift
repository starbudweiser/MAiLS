import Foundation

/// Sons de l'interface, fabriqués à la demande (maquette `maquettes/priorites_sons.html`) : aucun fichier, quelques Ko en mémoire.
public enum UISound: String, CaseIterable, Sendable {
    case send, receive, archive, trash, move, label, done, undo, error

    /// Groupe de réglage (Réglages › Sons).
    public enum Group: String, CaseIterable, Sendable { case receive, actions, labels, errors }
    public var group: Group {
        switch self {
        case .receive: .receive
        case .send, .archive, .trash, .move: .actions
        case .label, .done, .undo: .labels
        case .error: .errors
        }
    }
}

/// Timbre des sons : la famille change l'instrument, jamais le geste. Chaque action garde sa forme (montée, chute,
/// souffle, carillon), si bien qu'on la reconnaît quelle que soit la famille.
public enum SoundFamily: String, CaseIterable, Sendable {
    case felt, glass, wood
}

public enum SoundSynth {
    static let rate = 44_100.0

    /// Une note frappée (mailloche), un souffle (bruit filtré qui glisse) ou un choc sourd.
    private enum Event {
        case note(semitone: Double, at: Double, gain: Double, glideTo: Double? = nil, ring: Double = 1)
        case breath(at: Double, length: Double, from: Double, to: Double, gain: Double)
        case thud(at: Double, frequency: Double, gain: Double)
    }

    /// Instrument : partiels (rapport, amplitude, part de la tenue), tenue en secondes, attaque, coupure du passe-bas.
    private struct Timbre {
        var partials: [(ratio: Double, amp: Double, decay: Double)]
        var ring: Double
        var attack: Double
        var cutoff: Double
        var octave: Double
        var click: Double
    }

    private static func timbre(_ family: SoundFamily) -> Timbre {
        switch family {
        case .felt:   // mailloche feutrée sur une lame : rond, mat
            Timbre(partials: [(1, 1, 1), (2, 0.12, 0.5), (3, 0.04, 0.3)], ring: 0.17, attack: 0.005, cutoff: 2600, octave: 0, click: 0)
        case .glass:  // petite cloche de verre : clair, tenu
            Timbre(partials: [(1, 1, 1), (2.76, 0.3, 0.5), (5.4, 0.12, 0.3), (8.93, 0.05, 0.2)], ring: 0.42, attack: 0.002, cutoff: 9000, octave: 1, click: 0)
        case .wood:   // marimba : boisé, court, une pointe d'attaque
            Timbre(partials: [(1, 1, 1), (3.93, 0.22, 0.28), (9.2, 0.06, 0.12)], ring: 0.13, attack: 0.0015, cutoff: 6000, octave: 0, click: 0.12)
        }
    }

    /// Les gestes, en demi-tons autour du do (523 Hz). Gammes majeures et pentatoniques : rien de dissonant, sauf l'erreur, adoucie.
    private static func gesture(_ sound: UISound) -> [Event] {
        switch sound {
        case .receive:  // « ding-dong » : deux notes qui tombent d'une tierce, la seconde tenue
            [.note(semitone: 7, at: 0, gain: 0.55), .note(semitone: 4, at: 0.16, gain: 0.5, ring: 1.6)]
        case .send:     // un souffle qui monte, puis une note claire : le message s'envole
            [.breath(at: 0, length: 0.26, from: 500, to: 3200, gain: 0.32), .note(semitone: 12, at: 0.17, gain: 0.4, ring: 0.9)]
        case .archive:  // deux notes qui descendent et un choc doux : rangé dans la boîte
            [.note(semitone: 4, at: 0, gain: 0.45), .note(semitone: -3, at: 0.09, gain: 0.45), .thud(at: 0.1, frequency: 110, gain: 0.35)]
        case .trash:    // un souffle qui tombe et un choc grave : jeté
            [.breath(at: 0, length: 0.2, from: 2600, to: 380, gain: 0.34), .thud(at: 0.13, frequency: 75, gain: 0.5),
             .note(semitone: -12, at: 0.13, gain: 0.2, ring: 0.6)]
        case .move:     // un glissé court et une note : déplacé
            [.breath(at: 0, length: 0.12, from: 900, to: 1800, gain: 0.24), .note(semitone: 9, at: 0.07, gain: 0.35, ring: 0.7)]
        case .label:    // une seule note brève et haute : une étiquette posée
            [.note(semitone: 16, at: 0, gain: 0.38, ring: 0.6)]
        case .done:     // accord parfait qui monte, vite : c'est fait
            [.note(semitone: 0, at: 0, gain: 0.38), .note(semitone: 4, at: 0.065, gain: 0.38), .note(semitone: 7, at: 0.13, gain: 0.42, ring: 1.3)]
        case .undo:     // une note qui remonte en glissant : retour en arrière
            [.note(semitone: 0, at: 0, gain: 0.45, glideTo: 7, ring: 0.9)]
        case .error:    // deux notes graves, feutrées, qui baissent d'un demi-ton
            [.note(semitone: -9, at: 0, gain: 0.5, ring: 0.8), .note(semitone: -10, at: 0.14, gain: 0.5, ring: 1)]
        }
    }

    /// Le son en WAV mono 16 bits, prêt pour `NSSound(data:)`.
    public static func wav(_ sound: UISound, family: SoundFamily) -> Data {
        // L'erreur reste toujours douce, même en verre : pas de cloche aiguë pour un refus.
        let instrument = timbre(sound == .error ? .felt : family)
        let events = gesture(sound)
        let length = (events.map(start).max() ?? 0) + 1.2 + instrument.ring * 1.5
        var dry = [Double](repeating: 0, count: Int(length * rate))
        for event in events { render(event, instrument, into: &dry) }
        var mixed = room(dry, wet: family == .glass ? 0.14 : 0.1)
        normalize(&mixed, peak: sound == .receive ? 0.34 : sound == .error ? 0.24 : 0.28)
        return encode(trimmed(mixed))
    }

    private static func start(_ event: Event) -> Double {
        switch event {
        case .note(_, let at, _, _, _), .breath(let at, _, _, _, _), .thud(let at, _, _): at
        }
    }

    private static func render(_ event: Event, _ t: Timbre, into out: inout [Double]) {
        switch event {
        case .note(let semitone, let at, let gain, let glide, let ringScale):
            let base = 523.25 * pow(2, t.octave + semitone / 12)
            let target = glide.map { 523.25 * pow(2, t.octave + $0 / 12) }
            let ring = t.ring * ringScale
            let count = Int(min(2.5, ring * 7) * rate), first = Int(at * rate)
            let alpha = 1 - exp(-2 * Double.pi * t.cutoff / rate)
            var phases = [Double](repeating: 0, count: t.partials.count)
            var filtered = 0.0
            for i in 0..<count where first + i < out.count {
                let x = Double(i) / rate
                // Glissé rapide au début, puis la note se pose.
                let frequency = target.map { base * pow($0 / base, min(1, x / 0.12)) } ?? base
                var sample = 0.0
                for (k, p) in t.partials.enumerated() {
                    let f = frequency * p.ratio
                    guard f < rate / 2.2 else { continue }
                    phases[k] += f / rate
                    sample += sin(2 * .pi * phases[k]) * p.amp * exp(-x / (ring * p.decay))
                }
                filtered += alpha * (sample * min(1, x / t.attack) - filtered)
                var value = filtered
                if t.click > 0, i < 260 { value += t.click * noise(i) * (1 - Double(i) / 260) }
                out[first + i] += value * gain
            }
        case .breath(let at, let length, let from, let to, let gain):
            // Bruit passé dans un filtre passe-bande dont le centre glisse ; enveloppe en cloche.
            let first = Int(at * rate), count = Int(length * rate)
            var low = 0.0, band = 0.0
            for i in 0..<count where first + i < out.count {
                let x = Double(i) / Double(count)
                let f = 2 * sin(Double.pi * from * pow(to / from, x) / rate)
                low += f * band
                band += f * (noise(i &+ 7919) - low - 0.7 * band)
                out[first + i] += band * sin(Double.pi * pow(x, 0.7)) * gain
            }
        case .thud(let at, let frequency, let gain):
            // Sinus grave qui tombe vite : un choc sans claquement.
            let first = Int(at * rate), count = Int(0.18 * rate)
            var phase = 0.0
            for i in 0..<count where first + i < out.count {
                let x = Double(i) / rate
                phase += frequency * (1 + 0.6 * exp(-x / 0.015)) / rate
                out[first + i] += sin(2 * .pi * phase) * exp(-x / 0.045) * min(1, x / 0.003) * gain
            }
        }
    }

    /// Bruit blanc déterministe : le même son à chaque fois.
    private static func noise(_ i: Int) -> Double {
        var s = UInt32(truncatingIfNeeded: i &* 2_654_435_761 &+ 0x2545F491)
        s ^= s << 13; s ^= s >> 17; s ^= s << 5
        return Double(s) / Double(UInt32.max) * 2 - 1
    }

    /// Petite pièce (Schroeder : quatre peignes, deux passe-tout) : le son respire au lieu de s'arrêter net.
    private static func room(_ dry: [Double], wet: Double) -> [Double] {
        let combs: [(Int, Double)] = [(1116, 0.7), (1188, 0.69), (1277, 0.68), (1356, 0.67)]
        var tail = [Double](repeating: 0, count: dry.count)
        for (delay, feedback) in combs {
            var buffer = [Double](repeating: 0, count: delay), index = 0, damp = 0.0
            for i in dry.indices {
                let y = buffer[index]
                damp = y * 0.6 + damp * 0.4
                buffer[index] = dry[i] + damp * feedback
                index = (index + 1) % delay
                tail[i] += y / Double(combs.count)
            }
        }
        for delay in [556, 441] {
            var buffer = [Double](repeating: 0, count: delay), index = 0
            for i in tail.indices {
                let b = buffer[index]
                buffer[index] = tail[i] + b * 0.5
                index = (index + 1) % delay
                tail[i] = b - tail[i]
            }
        }
        return dry.indices.map { dry[$0] + tail[$0] * wet }
    }

    private static func normalize(_ samples: inout [Double], peak: Double) {
        let top = samples.map(abs).max() ?? 0
        guard top > 0 else { return }
        for i in samples.indices { samples[i] *= peak / top }
    }

    /// Coupe la queue inaudible (sous -50 dB) et adoucit les 40 dernières ms.
    private static func trimmed(_ samples: [Double]) -> [Double] {
        let end = (samples.lastIndex { abs($0) > 0.0025 } ?? 0) + 1
        var out = Array(samples.prefix(end))
        let fade = min(out.count, Int(0.04 * rate))
        for k in 0..<fade { out[out.count - fade + k] *= 1 - Double(k) / Double(fade) }
        return out
    }

    private static func encode(_ samples: [Double]) -> Data {
        var data = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = samples.count * 2
        data.append(contentsOf: Array("RIFF".utf8)); put(UInt32(36 + bytes))
        data.append(contentsOf: Array("WAVEfmt ".utf8)); put(UInt32(16)); put(UInt16(1)); put(UInt16(1))
        put(UInt32(rate)); put(UInt32(rate * 2)); put(UInt16(2)); put(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); put(UInt32(bytes))
        for s in samples { put(Int16(max(-1, min(1, s)) * 32_000)) }
        return data
    }
}
