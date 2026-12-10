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
    /// Host tells a phone which speaker it is: -1 left, 0 both, 1 right.
    case channel(pan: Double)
    /// Emoji reaction; guests send to host, host relays to everyone.
    case react(emoji: String, from: String)
    /// Host turns the light show on or off on every phone.
    case lightShow(on: Bool)
    /// Guest is sending the host a song file for the queue.
    case request(name: String, file: String, from: String)
    case voteSkip(id: String)
    case votes(count: Int, needed: Int)
    /// 3-2-1 countdown; the drop lands at host clock time `at`.
    case countdown(at: Double)
    /// Huge text flashed on every screen.
    case banner(text: String, from: String)
    case theme(index: Int, wave: Bool)
    /// This phone's place in the room, for the wave light effect.
    case seat(index: Int, total: Int)
    case masterVolume(Double)
    case sound(preset: Int)
    /// Play a YouTube video instead of a file.
    case youtube(id: String, videoID: String, title: String)
    /// Guest asks the host to queue a YouTube video.
    case requestYouTube(videoID: String, title: String, from: String)
    // Soundboard, shout-outs, fades
    case sfx(kind: Int, at: Double)
    case shoutFile(id: String)
    case shoutReady(id: String)
    case shout(id: String, at: Double, length: Double)
    case transitions(on: Bool)
    /// Fade the music in or out over `length` seconds from host time `start`; length 0 clears it.
    case fade(start: Double, length: Double, out: Bool)
    // Games
    case freeze(on: Bool)
    case potato(holder: String, boom: Bool)
    case spotlight(name: String)
    case guess(round: Int, choices: [String], at: Double, ends: Double)
    case answer(round: Int, choice: String, from: String)
    case guessResult(round: Int, answer: String, winner: String, scores: [String: Int])
    // Mic auto-sync
    case calibrate(start: Double, order: [String])
    case calibrated(ms: Int, from: String)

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

/// Sound presets the host can apply to every phone.
enum SoundPreset: Int, CaseIterable {
    case flat, bass, vocal, party, treble

    var name: String {
        switch self {
        case .flat: return "Flat"
        case .bass: return "Bass"
        case .vocal: return "Vocal"
        case .party: return "Party"
        case .treble: return "Treble"
        }
    }

    /// (low shelf, mid, high shelf, overall) in dB. Overall is lowered when boosting to avoid distortion.
    var gains: (low: Float, mid: Float, high: Float, global: Float) {
        switch self {
        case .flat: return (0, 0, 0, 0)
        case .bass: return (12, -1, 1, -6)
        case .vocal: return (-3, 5, 2, -3)
        case .party: return (8, -2, 6, -6)
        case .treble: return (-2, 0, 9, -4)
        }
    }
}

/// Audio engine player that starts at an exact moment on the local clock,
/// with an equalizer for bass boost and other presets.
final class SyncPlayer {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    /// Node volume and pan only apply at a mixer, so the player feeds a small mixer before the EQ.
    private let mix = AVAudioMixerNode()
    private let eq = AVAudioUnitEQ(numberOfBands: 3)
    /// Separate player for sound effects and shout-outs, mixed on top of the music.
    private let fxNode = AVAudioPlayerNode()
    static let fxFormat = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    private var bands = [Double](repeating: 0, count: 16)
    private var lastSpectrumAsk: Double = 0
    /// Fade (0...1) times duck (0...1) on the music only.
    var musicGain: Float = 1 { didSet { if abs(mix.outputVolume - musicGain) > 0.001 { mix.outputVolume = musicGain } } }
    private var file: AVAudioFile?
    private var generation = 0
    private var startPos: Double = 0
    private var startHost: Double = 0
    private var pausedPos: Double = 0
    private var levelDB: Float = -80
    private let levelLock = NSLock()

    private(set) var isPlaying = false
    /// True only when sound is really coming out (engine running and node playing).
    var isRendering: Bool { engine.isRunning && node.isPlaying }
    var onFinish: (() -> Void)?
    /// Called when the audio route changes (headphones, Bluetooth) and playback had to restart.
    var onRouteRestart: (() -> Void)?
    var volume: Float = 1 { didSet { node.volume = volume } }
    var pan: Float = 0 { didSet { node.pan = pan } }
    var preset: SoundPreset = .flat { didSet { applyPreset() } }

    init() {
        engine.attach(node)
        engine.attach(mix)
        engine.attach(eq)
        engine.attach(fxNode)
        let low = eq.bands[0]
        low.filterType = .lowShelf; low.frequency = 120; low.bypass = false
        let mid = eq.bands[1]
        mid.filterType = .parametric; mid.frequency = 1500; mid.bandwidth = 1.2; mid.bypass = false
        let high = eq.bands[2]
        high.filterType = .highShelf; high.frequency = 8000; high.bypass = false
        applyPreset()
        engine.connect(node, to: mix, format: nil)
        engine.connect(mix, to: eq, format: nil)
        engine.connect(eq, to: engine.mainMixerNode, format: nil)
        engine.connect(fxNode, to: engine.mainMixerNode, format: Self.fxFormat)
        engine.mainMixerNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
            self?.measure(buffer)
        }
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            guard let self else { return }
            try? self.engine.start()
            if self.isPlaying { self.onRouteRestart?() }
        }
        // Phone calls, Siri, alarms: restart and re-lock when the interruption ends.
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard let self,
                  let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
            try? AVAudioSession.sharedInstance().setActive(true)
            try? self.engine.start()
            if self.isPlaying { self.onRouteRestart?() }
        }
    }

    private func applyPreset() {
        let g = preset.gains
        eq.bands[0].gain = g.low
        eq.bands[1].gain = g.mid
        eq.bands[2].gain = g.high
        eq.globalGain = g.global
    }

    private func measure(_ buffer: AVAudioPCMBuffer) {
        guard let data = buffer.floatChannelData, buffer.frameLength > 0 else { return }
        let n = Int(buffer.frameLength)
        var sum: Float = 0
        let ch = data[0]
        for i in 0..<n { sum += ch[i] * ch[i] }
        let rms = (sum / Float(n)).squareRoot()
        let db = 20 * log10(max(rms, 0.000_01))
        // 16 log-spaced bands (60 Hz – 12 kHz) with the Goertzel algorithm, for the visualizer.
        // Skipped unless a visualizer asked for them in the last second.
        guard clockNow() - lastSpectrumAsk < 1 else {
            levelLock.lock(); levelDB = db; levelLock.unlock()
            return
        }
        let sr = Float(buffer.format.sampleRate)
        let count = min(n, 1024)
        var out = [Double](repeating: 0, count: 16)
        for b in 0..<16 {
            let f = 60 * pow(200, Float(b) / 15)
            let k = 2 * cos(2 * Float.pi * f / sr)
            var s1: Float = 0, s2: Float = 0
            for i in 0..<count {
                let s0 = ch[i] + k * s1 - s2
                s2 = s1; s1 = s0
            }
            let power = max(s1 * s1 + s2 * s2 - k * s1 * s2, 0)
            let mag = power.squareRoot() / Float(count)
            let bdb = 20 * log10(max(mag, 0.000_01))
            out[b] = Double(min(max((bdb + 60) / 50, 0), 1))
        }
        levelLock.lock(); levelDB = db; bands = out; levelLock.unlock()
    }

    /// 0...1 loudness right now, for the light show.
    func level() -> Double {
        guard isPlaying else { return 0 }
        levelLock.lock(); let db = levelDB; levelLock.unlock()
        return Double(min(max((db + 50) / 50, 0), 1))
    }

    /// 16 bars, 0...1, for the visualizer.
    func spectrum() -> [Double] {
        guard isPlaying else { return [Double](repeating: 0, count: 16) }
        levelLock.lock(); defer { levelLock.unlock() }
        lastSpectrumAsk = clockNow()
        return bands
    }

    func ensureRunning() { if !engine.isRunning { try? engine.start() } }

    /// Play a sound effect or shout-out so it comes out at local clock time `localTime`.
    func playFX(_ buffer: AVAudioPCMBuffer, atLocal localTime: Double) {
        ensureRunning()
        let start = max(localTime - AVAudioSession.sharedInstance().outputLatency, clockNow() + 0.03)
        fxNode.scheduleBuffer(buffer, at: AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: start)), options: [], completionHandler: nil)
        if !fxNode.isPlaying { fxNode.play() }
    }

    func stopFX() { fxNode.stop() }

    /// Read any audio file into a buffer in the effects format (for shout-outs).
    static func loadFXBuffer(_ url: URL) -> AVAudioPCMBuffer? {
        guard let file = try? AVAudioFile(forReading: url),
              let src = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: src)) != nil,
              let conv = AVAudioConverter(from: file.processingFormat, to: fxFormat) else { return nil }
        let ratio = fxFormat.sampleRate / file.processingFormat.sampleRate
        guard let dst = AVAudioPCMBuffer(pcmFormat: fxFormat, frameCapacity: AVAudioFrameCount(Double(src.frameLength) * ratio) + 1024) else { return nil }
        var fed = false
        var err: NSError?
        conv.convert(to: dst, error: &err) { _, status in
            if fed { status.pointee = .endOfStream; return nil }
            fed = true
            status.pointee = .haveData
            return src
        }
        return err == nil ? dst : nil
    }

    static func configureSession() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default, options: [])
        try? s.setActive(true)
    }

    var duration: Double {
        guard let f = file else { return 0 }
        return Double(f.length) / f.processingFormat.sampleRate
    }

    var currentTime: Double {
        guard isPlaying else { return pausedPos }
        return startPos + max(0, clockNow() - startHost)
    }

    func load(_ url: URL) throws {
        stop()
        let f = try AVAudioFile(forReading: url)
        engine.stop()
        engine.disconnectNodeOutput(node)
        engine.disconnectNodeOutput(mix)
        engine.disconnectNodeOutput(eq)
        let stereo = AVAudioFormat(standardFormatWithSampleRate: f.processingFormat.sampleRate, channels: 2)
        engine.connect(node, to: mix, format: f.processingFormat)
        engine.connect(mix, to: eq, format: stereo)
        engine.connect(eq, to: engine.mainMixerNode, format: stereo)
        engine.prepare()
        try engine.start()
        file = f
        pausedPos = 0
        node.volume = volume
        node.pan = pan
    }

    func unload() {
        stop()
        file = nil
    }

    /// Play from `position` so the sound leaves the speaker at local clock time `localTime`.
    func play(from position: Double, atLocal localTime: Double) {
        guard let f = file else { return }
        if !engine.isRunning { try? engine.start() }
        generation += 1
        let gen = generation
        node.stop()

        let rate = f.processingFormat.sampleRate
        let latency = AVAudioSession.sharedInstance().outputLatency
        var start = localTime - latency
        var pos = position
        let earliest = clockNow() + 0.05
        if start < earliest {             // running late: skip ahead in the song instead
            pos += earliest - start
            start = earliest
        }
        if pos < 0 {                      // song starts later than this moment
            start -= pos
            pos = 0
        }
        let startFrame = AVAudioFramePosition(pos * rate)
        guard startFrame < f.length else { return }
        let frames = AVAudioFrameCount(f.length - startFrame)

        node.scheduleSegment(f, startingFrame: startFrame, frameCount: frames, at: nil,
                             completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.generation == gen else { return }
                // The engine also fires this when it gets interrupted mid-song.
                // Only treat it as the real end if we're actually near the end.
                guard self.currentTime >= self.duration - 1.0 else {
                    self.onRouteRestart?()
                    return
                }
                self.isPlaying = false
                self.pausedPos = 0
                self.onFinish?()
            }
        }
        // AVAudioTime host time uses the same mach clock as clockNow().
        node.play(at: AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: start)))
        startPos = pos
        startHost = start
        isPlaying = true
    }

    func pause(at position: Double) {
        generation += 1
        node.stop()
        isPlaying = false
        pausedPos = min(max(0, position), duration)
    }

    func stop() {
        generation += 1
        node.stop()
        isPlaying = false
    }
}

/// Flashes the camera flash on beats during the light show.
final class Torch {
    private let device = AVCaptureDevice.default(for: .video)
    private var lastFlash: Double = 0
    private var isOn = false

    var available: Bool { device?.hasTorch ?? false }

    func flash() {
        let now = clockNow()
        guard now - lastFlash > 0.12 else { return }   // at most ~8 flashes a second
        lastFlash = now
        set(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in self?.set(false) }
    }

    func off() { if isOn { set(false) } }

    private func set(_ on: Bool) {
        guard let d = device, d.hasTorch, (try? d.lockForConfiguration()) != nil else { return }
        if on { try? d.setTorchModeOn(level: 1.0) } else { d.torchMode = .off }
        d.unlockForConfiguration()
        isOn = on
    }
}
