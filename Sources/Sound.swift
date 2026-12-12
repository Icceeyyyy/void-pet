import Cocoa

enum SFX: CaseIterable {
    case whoosh, whooshSoft, pop, gulp, chime, flutter
}

/// Void's sounds, synthesised at launch (no audio files needed).
final class SoundBank {
    var enabled = true
    /// Shy mode silences Void without changing your Sounds setting.
    var suppressed = false
    var volume: Float = 0.5
    private var sounds: [SFX: NSSound] = [:]
    private var playing: [NSSound] = []

    init() {
        for s in SFX.allCases {
            if let snd = NSSound(data: Synth.wav(s)) { sounds[s] = snd }
        }
    }

    func play(_ s: SFX, volume v: Float = 1) {
        guard enabled, !suppressed, let base = sounds[s], let snd = base.copy() as? NSSound else { return }
        snd.volume = volume * v
        snd.play()
        playing.removeAll { !$0.isPlaying }
        playing.append(snd)
    }
}

enum Synth {
    static let rate = 44_100.0

    static func wav(_ s: SFX) -> Data {
        switch s {
        case .whoosh: return encode(whoosh(duration: 0.85, low: 220, peak: 1900, gain: 1.0, panFrom: -0.7, panTo: 0.7))
        case .whooshSoft: return encode(whoosh(duration: 0.55, low: 380, peak: 1250, gain: 0.7, panFrom: 0.5, panTo: -0.3))
        case .pop: return encode(pop())
        case .gulp: return encode(gulp())
        case .chime: return encode(chime())
        case .flutter: return encode(flutter())
        }
    }

    // MARK: Building blocks

    /// RBJ band-pass biquad, coefficients recomputed as the centre frequency moves.
    private struct BandPass {
        var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
        mutating func process(_ x: Double, freq: Double, q: Double) -> Double {
            let w0 = 2 * Double.pi * freq / Synth.rate
            let alpha = sin(w0) / (2 * q)
            let a0 = 1 + alpha
            let b0 = alpha / a0, b2 = -alpha / a0
            let a1 = -2 * cos(w0) / a0, a2 = (1 - alpha) / a0
            let y = b0 * x + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1; x1 = x; y2 = y1; y1 = y
            return y
        }
    }

    private struct LowPass {
        var y = 0.0
        mutating func process(_ x: Double, cutoff: Double) -> Double {
            let a = 1 - exp(-2 * Double.pi * cutoff / Synth.rate)
            y += a * (x - y)
            return y
        }
    }

    /// Stereo samples (left, right) in -1…1.
    private typealias Stereo = [(Double, Double)]

    private static func whoosh(duration: Double, low: Double, peak: Double, gain: Double,
                               panFrom: Double, panTo: Double) -> Stereo {
        var rng = RNG(42)
        var bp1 = BandPass(), bp2 = BandPass(), lp = LowPass()
        let n = Int(duration * rate)
        var out: Stereo = []
        out.reserveCapacity(n)
        for i in 0..<n {
            let t = Double(i) / Double(n)
            let noise = rng.next() * 2 - 1
            // The air rushes past: the band sweeps up, then falls away.
            let sweep = sin(Double.pi * pow(t, 0.8))
            let f = low + (peak - low) * sweep * sweep
            let airy = bp1.process(noise, freq: f, q: 1.4) + 0.6 * bp2.process(noise, freq: f * 1.9, q: 2.2)
            let body = lp.process(noise, cutoff: 160 + 260 * sweep) * 2.2
            let env = pow(sin(Double.pi * pow(t, 0.65)), 2) * (1 - 0.35 * t)
            let v = (airy + body * 0.55) * env * gain
            let pan = panFrom + (panTo - panFrom) * t
            out.append((v * (1 - pan) * 0.5 * 1.4, v * (1 + pan) * 0.5 * 1.4))
        }
        return normalize(out, peak: 0.85 * gain)
    }

    private static func pop() -> Stereo {
        let n = Int(0.11 * rate)
        var phase = 0.0
        return normalize((0..<n).map { i in
            let t = Double(i) / rate
            let f = 520 * pow(1.9, t / 0.11)
            phase += 2 * Double.pi * f / rate
            let env = min(1, t / 0.003) * exp(-t * 38)
            let v = sin(phase) * env
            return (v, v)
        }, peak: 0.6)
    }

    private static func gulp() -> Stereo {
        var rng = RNG(7)
        let n = Int(0.24 * rate)
        var phase = 0.0
        return normalize((0..<n).map { i in
            let t = Double(i) / rate
            let f = 260 * pow(0.42, t / 0.24)
            phase += 2 * Double.pi * f / rate
            let env = min(1, t / 0.01) * exp(-t * 14)
            let click = t < 0.012 ? (rng.next() * 2 - 1) * (1 - t / 0.012) * 0.4 : 0
            let v = sin(phase) * env + sin(phase * 2.01) * env * 0.25 + click
            return (v, v)
        }, peak: 0.75)
    }

    private static func chime() -> Stereo {
        let notes: [(Double, Double, Double)] = [(784, 0.0, 1.0), (1175, 0.09, 0.8), (1568, 0.18, 0.6)]
        let n = Int(1.6 * rate)
        return normalize((0..<n).map { i in
            let t = Double(i) / rate
            var l = 0.0, r = 0.0
            for (k, note) in notes.enumerated() {
                let tt = t - note.1
                guard tt > 0 else { continue }
                let env = min(1, tt / 0.004) * exp(-tt * 3.2) * note.2
                let v = (sin(2 * Double.pi * note.0 * tt) + 0.2 * sin(2 * Double.pi * note.0 * 2.76 * tt) * exp(-tt * 9)) * env
                let pan = Double(k - 1) * 0.4
                l += v * (1 - pan) * 0.5
                r += v * (1 + pan) * 0.5
            }
            return (l, r)
        }, peak: 0.55)
    }

    private static func flutter() -> Stereo {
        var rng = RNG(99)
        var bp = BandPass()
        let n = Int(0.38 * rate)
        return normalize((0..<n).map { i in
            let t = Double(i) / rate
            let noise = rng.next() * 2 - 1
            let flap = 0.5 + 0.5 * sin(2 * Double.pi * 23 * t)
            let env = min(1, t / 0.02) * exp(-t * 7)
            let v = bp.process(noise, freq: 900 + 500 * flap, q: 1.1) * flap * env
            return (v, v * 0.9)
        }, peak: 0.5)
    }

    private static func normalize(_ s: Stereo, peak: Double) -> Stereo {
        let m = s.reduce(0.0) { max($0, abs($1.0), abs($1.1)) }
        guard m > 0 else { return s }
        let k = peak / m
        // Short fades at both ends so nothing clicks.
        let fade = Int(0.004 * rate)
        return s.enumerated().map { i, v in
            let edge = min(1, Double(min(i, s.count - 1 - i)) / Double(fade))
            return (v.0 * k * edge, v.1 * k * edge)
        }
    }

    /// 16-bit stereo PCM WAV.
    private static func encode(_ s: Stereo) -> Data {
        var d = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 2)) }
        let bytes = UInt32(s.count * 4)
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + bytes)
        d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(2); u32(UInt32(rate)); u32(UInt32(rate) * 4); u16(4); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(bytes)
        for (l, r) in s {
            u16(UInt16(bitPattern: Int16(max(-1, min(1, l)) * 32767)))
            u16(UInt16(bitPattern: Int16(max(-1, min(1, r)) * 32767)))
        }
        return d
    }

    /// For checking the synthesis offline.
    static func write(to dir: String) {
        for s in SFX.allCases {
            try? wav(s).write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(s).wav"))
        }
    }
}
