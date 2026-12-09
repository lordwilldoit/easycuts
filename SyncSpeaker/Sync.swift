import Foundation
import QuartzCore
import AVFoundation

/// Monotonic clock in seconds (mach time). All sync math uses this.
func clockNow() -> Double { CACurrentMediaTime() }

/// Everything sent between phones.
enum Wire: Codable {
    case ping(t0: Double)
    case pong(t0: Double, host: Double)
    case track(id: String, name: String, file: String)
    case ready(id: String)
    /// Start `id` at `position` seconds into the song, at host clock time `at`.
    case play(id: String, at: Double, position: Double)
    case pause(id: String, position: Double)
    case stop
    case report(rttMs: Int)

    func encoded() -> Data? { try? JSONEncoder().encode(self) }
    static func decode(_ data: Data) -> Wire? { try? JSONDecoder().decode(Wire.self, from: data) }
}

/// NTP-style estimate of (host clock − local clock), keeping the
/// lowest-latency round trips since those are the most accurate.
final class ClockEstimator {
    private struct Sample { let offset: Double; let rtt: Double }
    private var samples: [Sample] = []
    private let lock = NSLock()

    func reset() { lock.lock(); samples.removeAll(); lock.unlock() }

    func add(t0: Double, host: Double, t1: Double) {
        let rtt = t1 - t0
        guard rtt >= 0, rtt < 0.5 else { return }
        lock.lock(); defer { lock.unlock() }
        samples.append(Sample(offset: host - (t0 + t1) / 2, rtt: rtt))
        if samples.count > 80 { samples.removeFirst(samples.count - 80) }
    }

    var sampleCount: Int { lock.lock(); defer { lock.unlock() }; return samples.count }

    /// (offset seconds, best round trip seconds)
    var estimate: (offset: Double, rtt: Double)? {
        lock.lock(); defer { lock.unlock() }
        guard !samples.isEmpty else { return nil }
        let keep = max(3, samples.count / 4)
        let best = samples.sorted { $0.rtt < $1.rtt }.prefix(keep)
        let offsets = best.map(\.offset).sorted()
        return (offsets[offsets.count / 2], best.first!.rtt)
    }
}

/// AVAudioPlayer that can start at an exact moment on the local clock.
final class SyncPlayer: NSObject, AVAudioPlayerDelegate {
    private(set) var player: AVAudioPlayer?
    var onFinish: (() -> Void)?
    var volume: Float = 1 { didSet { player?.volume = volume } }

    static func configureSession() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default, options: [])
        try? s.setActive(true)
    }

    var duration: Double { player?.duration ?? 0 }
    var currentTime: Double { player?.currentTime ?? 0 }
    var isPlaying: Bool { player?.isPlaying ?? false }

    func load(_ url: URL) throws {
        stop()
        let p = try AVAudioPlayer(contentsOf: url)
        p.delegate = self
        p.volume = volume
        p.prepareToPlay()
        player = p
    }

    func unload() { stop(); player = nil }

    /// Play from `position` so the sound leaves the speaker at local clock time `localTime`.
    func play(from position: Double, atLocal localTime: Double) {
        guard let p = player else { return }
        p.stop()
        let latency = AVAudioSession.sharedInstance().outputLatency
        var delay = localTime - clockNow() - latency
        var pos = position
        let minDelay = 0.05
        if delay < minDelay {           // running late: skip ahead in the song instead
            pos += minDelay - delay
            delay = minDelay
        }
        if pos < 0 {                    // song starts later than this moment
            delay -= pos
            pos = 0
        }
        guard pos < p.duration else { return }
        p.currentTime = pos
        p.prepareToPlay()
        p.play(atTime: p.deviceCurrentTime + delay)
    }

    func pause(at position: Double) {
        guard let p = player else { return }
        p.pause()
        p.currentTime = min(max(0, position), p.duration)
    }

    func stop() { player?.stop() }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async { self.onFinish?() }
    }
}
