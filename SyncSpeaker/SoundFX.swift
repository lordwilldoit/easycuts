import AVFoundation

/// Soundboard effects, synthesized in code so every phone (and the browser page,
/// which runs the same recipe) makes exactly the same sound.
enum SoundFX: Int, CaseIterable {
    case airHorn, drumRoll, applause, scratch, click

    static let board: [SoundFX] = [.airHorn, .drumRoll, .applause, .scratch]

    var name: String {
        switch self {
        case .airHorn: return "Air horn"
        case .drumRoll: return "Drum roll"
        case .applause: return "Applause"
        case .scratch: return "Scratch"
        case .click: return "Click"
        }
    }

    var emoji: String {
        switch self {
        case .airHorn: return "📯"
        case .drumRoll: return "🥁"
        case .applause: return "👏"
        case .scratch: return "💿"
        case .click: return "•"
        }
    }

    private static var cache: [SoundFX: AVAudioPCMBuffer] = [:]

    var buffer: AVAudioPCMBuffer {
        if let b = Self.cache[self] { return b }
        let samples = Self.render(self, sampleRate: 44100)
        let fmt = SyncPlayer.fxFormat
        let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(samples.count))!
        buf.frameLength = AVAudioFrameCount(samples.count)
        for ch in 0..<Int(fmt.channelCount) {
            let p = buf.floatChannelData![ch]
            for i in 0..<samples.count { p[i] = samples[i] }
        }
        Self.cache[self] = buf
        return buf
    }

    /// Same tiny random generator as the web page, so noise is identical everywhere.
    private struct RNG {
        var state: UInt32 = 12345
        mutating func next() -> Float {
            state = state &* 1664525 &+ 1013904223
            return Float(state >> 8) / Float(1 << 24) * 2 - 1
        }
    }

    static func render(_ fx: SoundFX, sampleRate sr: Float) -> [Float] {
        var rng = RNG()
        func frac(_ x: Float) -> Float { x - floor(x) }
        switch fx {
        case .airHorn:
            // Three blasts: short, short, long. Detuned sawtooth chord.
            let n = Int(sr * 1.35)
            var out = [Float](repeating: 0, count: n)
            let blasts: [(Float, Float)] = [(0, 0.17), (0.24, 0.41), (0.48, 1.35)]
            for i in 0..<n {
                let t = Float(i) / sr
                guard let b = blasts.first(where: { t >= $0.0 && t < $0.1 }) else { continue }
                let local = t - b.0, len = b.1 - b.0
                let env = min(local / 0.015, 1) * min((len - local) / 0.04, 1)
                let vib = 1 + 0.006 * sin(2 * .pi * 6 * t)
                var v: Float = 0
                for f in [466.0, 470.0, 587.0, 698.0] as [Float] { v += 2 * frac(t * f * vib) - 1 }
                out[i] = max(-0.9, min(0.9, v * 0.32)) * env
            }
            return out
        case .drumRoll:
            let n = Int(sr * 2.4)
            var out = [Float](repeating: 0, count: n)
            var hitT: Float = 0
            while hitT < 1.6 {
                let start = Int(hitT * sr)
                let amp = 0.25 + 0.55 * (hitT / 1.6)
                for j in 0..<Int(sr * 0.03) where start + j < n {
                    out[start + j] += rng.next() * amp * exp(-Float(j) / (sr * 0.008))
                }
                hitT += 0.04
            }
            let crash = Int(1.65 * sr)       // final crash
            for j in 0..<(n - crash) { out[crash + j] += rng.next() * 0.8 * exp(-Float(j) / (sr * 0.25)) }
            return out.map { max(-0.95, min(0.95, $0)) }
        case .applause:
            let n = Int(sr * 2.6)
            var out = [Float](repeating: 0, count: n)
            for _ in 0..<170 {
                let start = Int((rng.next() * 0.5 + 0.5) * Float(n - Int(sr * 0.05)))
                let amp = 0.18 + 0.12 * rng.next()
                var prev: Float = 0
                for j in 0..<Int(sr * 0.02) where start + j < n {
                    let w = rng.next()
                    let hp = w - prev; prev = w          // brighter, clap-like noise
                    out[start + j] += hp * amp * exp(-Float(j) / (sr * 0.004))
                }
            }
            for i in 0..<n {
                let t = Float(i) / Float(n)
                out[i] = max(-0.95, min(0.95, out[i] * min(t / 0.1, 1) * min((1 - t) / 0.3, 1)))
            }
            return out
        case .scratch:
            let n = Int(sr * 0.7)
            var out = [Float](repeating: 0, count: n)
            var phase: Float = 0
            for i in 0..<n {
                let t = Float(i) / sr
                let sweep: Float = t < 0.3 ? 220 + 2600 * (t / 0.3) : 2820 - 2500 * ((t - 0.3) / 0.4)
                phase += sweep / sr
                let env = min(t / 0.02, 1) * min((0.7 - t) / 0.1, 1)
                out[i] = (0.45 * sin(2 * .pi * phase) + 0.35 * rng.next() * abs(sin(2 * .pi * phase * 0.5))) * env
            }
            return out
        case .click:
            let n = Int(sr * 0.012)
            return (0..<n).map { i in rng.next() * 0.95 * exp(-Float(i) / (sr * 0.0025)) }
        }
    }
}
