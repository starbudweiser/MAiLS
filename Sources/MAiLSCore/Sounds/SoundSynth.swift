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

public enum SoundFamily: String, CaseIterable, Sendable {
    case felt, glass, wood
}

public enum SoundSynth {
    static let rate = 44_100.0

    private enum Wave { case sine, triangle }

    private struct Voice {
        var start: Double, length: Double, gain: Double
        var kind: Kind
        enum Kind { case tone(from: Double, to: Double?, wave: Wave), noise(center: Double) }
    }

    /// Le son en WAV mono 16 bits, prêt pour `NSSound(data:)`.
    public static func wav(_ sound: UISound, family: SoundFamily) -> Data {
        let (voices, cutoff, level) = recipe(sound, family)
        let total = (voices.map { $0.start + $0.length }.max() ?? 0) + 0.03
        var samples = [Double](repeating: 0, count: Int(total * rate))
        for voice in voices { render(voice, cutoff: cutoff, level: level, into: &samples) }
        return encode(samples)
    }

    private static func recipe(_ sound: UISound, _ family: SoundFamily) -> ([Voice], Double, Double) {
        func t(_ f: Double, _ at: Double, _ d: Double, _ w: Wave = .sine, _ g: Double = 0.25, _ to: Double? = nil) -> Voice {
            Voice(start: at, length: d, gain: g, kind: .tone(from: f, to: to, wave: w))
        }
        func n(_ at: Double, _ d: Double, _ center: Double, _ g: Double = 0.2) -> Voice {
            Voice(start: at, length: d, gain: g, kind: .noise(center: center))
        }
        switch family {
        case .felt:
            let v: [Voice] = switch sound {
            case .send: [t(330, 0, 0.35, .sine, 0.25, 660)]
            case .receive: [t(523, 0, 0.4), t(659, 0.12, 0.5)]
            case .archive: [t(440, 0, 0.18, .sine, 0.25, 294)]
            case .trash: [t(220, 0, 0.22, .triangle, 0.3, 140)]
            case .label: [t(587, 0, 0.2, .sine, 0.22)]
            case .done: [t(523, 0, 0.15), t(784, 0.09, 0.3)]
            case .undo: [t(392, 0, 0.2, .sine, 0.22, 523)]
            case .move: [t(349, 0, 0.14, .sine, 0.2)]
            case .error: [t(233, 0, 0.25, .triangle, 0.25), t(220, 0.16, 0.3, .triangle, 0.25)]
            }
            return (v, 1800, 1)
        case .glass:
            let v: [Voice] = switch sound {
            case .send: [t(1047, 0, 0.25), t(1568, 0.06, 0.35, .sine, 0.15)]
            case .receive: [t(1319, 0, 0.6, .sine, 0.2), t(1760, 0.1, 0.7, .sine, 0.14)]
            case .archive: [t(1175, 0, 0.2, .sine, 0.2, 880)]
            case .trash: [t(660, 0, 0.25, .sine, 0.25, 440)]
            case .label: [t(1568, 0, 0.3, .sine, 0.18)]
            case .done: [t(1319, 0, 0.25, .sine, 0.18), t(1976, 0.08, 0.4, .sine, 0.14)]
            case .undo: [t(988, 0, 0.25, .sine, 0.18, 1319)]
            case .move: [t(1397, 0, 0.15, .sine, 0.15)]
            case .error: [t(523, 0, 0.3, .sine, 0.22), t(494, 0.15, 0.35, .sine, 0.22)]
            }
            return (v, 6000, 0.8)
        case .wood:
            let v: [Voice] = switch sound {
            case .send: [n(0, 0.06, 1800, 0.35), t(392, 0.02, 0.18, .triangle, 0.25, 523)]
            case .receive: [n(0, 0.05, 1200, 0.3), n(0.13, 0.05, 1600, 0.3)]
            case .archive: [n(0, 0.05, 900, 0.4), t(196, 0, 0.12, .triangle, 0.2)]
            case .trash: [n(0, 0.09, 500, 0.45)]
            case .label: [n(0, 0.04, 2200, 0.35)]
            case .done: [n(0, 0.04, 1400, 0.3), n(0.08, 0.04, 2100, 0.3)]
            case .undo: [n(0, 0.04, 2100, 0.3), n(0.08, 0.04, 1400, 0.3)]
            case .move: [n(0, 0.04, 1100, 0.3)]
            case .error: [t(147, 0, 0.2, .triangle, 0.3), n(0.1, 0.08, 400, 0.35)]
            }
            return (v, 3000, 1)
        }
    }

    private static func render(_ voice: Voice, cutoff: Double, level: Double, into out: inout [Double]) {
        let first = Int(voice.start * rate), count = Int(voice.length * rate)
        let peak = voice.gain * level
        switch voice.kind {
        case .tone(let from, let to, let wave):
            // Passe-bas à un pôle, attaque de 6 ms, chute exponentielle jusqu'à -80 dB.
            let alpha = 1 - exp(-2 * Double.pi * cutoff / rate)
            var phase = 0.0, filtered = 0.0
            for i in 0..<count where first + i < out.count {
                let x = Double(i) / rate
                let frequency = to.map { from * pow($0 / from, x / voice.length) } ?? from
                phase += frequency / rate
                let p = phase.truncatingRemainder(dividingBy: 1)
                let raw = wave == .sine ? sin(2 * .pi * p) : (p < 0.5 ? 4 * p - 1 : 3 - 4 * p)
                filtered += alpha * (raw - filtered)
                let envelope = x < 0.006 ? x / 0.006 : pow(0.0001, (x - 0.006) / max(0.001, voice.length - 0.006))
                out[first + i] += filtered * envelope * peak
            }
        case .noise(let center):
            // Passe-bande (Q = 4) sur un bruit qui s'éteint au cube : un clic mat. Graine fixe : le même son à chaque fois.
            let w = 2 * Double.pi * center / rate, q = 4.0
            let a = sin(w) / (2 * q), a0 = 1 + a
            let b0 = a / a0, b2 = -a / a0, a1 = -2 * cos(w) / a0, a2 = (1 - a) / a0
            var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
            var seed: UInt32 = 0x2545F491
            for i in 0..<count where first + i < out.count {
                seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
                let x = (Double(seed) / Double(UInt32.max)) * 2 - 1
                let input = x * pow(1 - Double(i) / Double(count), 3)
                let y = b0 * input + b2 * x2 - a1 * y1 - a2 * y2
                x2 = x1; x1 = input; y2 = y1; y1 = y
                out[first + i] += y * peak * 3
            }
        }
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
