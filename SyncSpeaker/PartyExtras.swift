import Foundation
import AVFoundation
import MultipeerConnectivity

struct GuessRound: Equatable {
    let round: Int
    let choices: [String]
    let at: Double      // host clock: snippet starts
    let ends: Double    // host clock: answers close
    var myChoice: String?
}

struct GuessResult: Equatable {
    let id = UUID()
    let answer: String
    let winner: String
}

struct HistoryItem: Identifiable {
    let id = UUID()
    let name: String
    let url: URL?
    let youtubeID: String?
}

/// Records the microphone on its own engine, stamping each chunk with the mach clock.
final class MicRecorder {
    private let engine = AVAudioEngine()
    private var chunks: [(t: Double, samples: [Float])] = []
    private let lock = NSLock()
    private(set) var sampleRate: Double = 48000

    func start() throws {
        let s = AVAudioSession.sharedInstance()
        try s.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .mixWithOthers])
        try s.setActive(true)
        let input = engine.inputNode
        let fmt = input.outputFormat(forBus: 0)
        sampleRate = fmt.sampleRate
        let inLatency = s.inputLatency
        input.installTap(onBus: 0, bufferSize: 1024, format: fmt) { [weak self] buf, when in
            guard let self, let data = buf.floatChannelData, when.isHostTimeValid else { return }
            let t = AVAudioTime.seconds(forHostTime: when.hostTime) - inLatency
            let arr = Array(UnsafeBufferPointer(start: data[0], count: Int(buf.frameLength)))
            self.lock.lock(); self.chunks.append((t, arr)); self.lock.unlock()
        }
        engine.prepare()
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        SyncPlayer.configureSession()
    }

    /// Time of the first loud click between `from` and `to` (local clock), or nil.
    func onset(from: Double, to: Double) -> Double? {
        lock.lock(); let cs = chunks; lock.unlock()
        let dt = 1 / sampleRate
        // Noise floor from the 100 ms before the window.
        var floorVals: [Float] = []
        for c in cs {
            for (i, v) in c.samples.enumerated() {
                let t = c.t + Double(i) * dt
                if t >= from - 0.1 && t < from { floorVals.append(abs(v)) }
            }
        }
        floorVals.sort()
        let noise = floorVals.isEmpty ? 0.005 : floorVals[floorVals.count * 9 / 10]
        let threshold = max(noise * 8, 0.04)
        for c in cs {
            let end = c.t + Double(c.samples.count) * dt
            guard end >= from, c.t <= to else { continue }
            for (i, v) in c.samples.enumerated() {
                let t = c.t + Double(i) * dt
                if t >= from && t <= to && abs(v) > threshold { return t }
            }
        }
        return nil
    }
}

func median(_ xs: [Double]) -> Double? {
    guard !xs.isEmpty else { return nil }
    let s = xs.sorted()
    return s[s.count / 2]
}

extension PartySession {
    var myName: String { myPeer.displayName }

    /// Everyone in the party: this phone, app guests, browser guests.
    func allNames() -> [String] {
        var names = [myName] + peers.map(\.name) + webGuests
        var seen = Set<String>()
        names = names.filter { seen.insert($0).inserted }
        return names
    }

    // MARK: - 20 Hz tick: fades, ducking, game timers

    func startFXTimer() {
        fxTimer?.invalidate()
        let t = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.fxTick() }
        RunLoop.main.add(t, forMode: .common)
        fxTimer = t
    }

    func musicFade() -> Double {
        var g = 1.0
        if transitionsOn, isPlaying, duration > 10 {
            let p = timelinePosition()
            g *= min(1, max(0, (duration - p) / 4))       // fade out over the last 4 s
            if p < 1.5 { g *= max(0.05, p / 1.5) }        // fade in
        }
        if let f = fadeEvent, f.length > 0 {
            let x = min(1, max(0, (hostNow - f.start) / f.length))
            g *= f.out ? 1 - x : x
        }
        if clockNow() < duckUntil { g *= 0.3 }           // shout-out playing
        return g
    }

    func fxTick() {
        let g = musicFade()
        audio.musicGain = Float(g)
        if isYouTube, abs(g - lastAppliedFade) > 0.03 { youtube.volume = volume * masterVolume * g }
        lastAppliedFade = g
        guard role == .host else { return }
        let now = clockNow()

        // Shout-out: fire once every guest has the clip (or after 5 s).
        if let p = pendingShout, now > p.deadline || peers.allSatisfy({ shoutAcks.contains($0.peer) }) {
            pendingShout = nil
            fireShout(p.id, length: p.length)
        }
        // Freeze dance
        if freezeGameOn {
            if frozen, let u = unfreezeAt, now >= u {
                unfreezeAt = nil
                setFrozen(false)
                play()
                nextFreezeAt = now + Double.random(in: 10...22)
            } else if !frozen, isPlaying, let n = nextFreezeAt, now >= n {
                nextFreezeAt = nil
                pause()
                setFrozen(true)
                unfreezeAt = now + Double.random(in: 3...5)
            }
        }
        // Hot potato
        if potatoOn {
            if now >= boomAt {
                potatoOn = false
                pause()
                broadcastPotato(potatoHolder ?? "", boom: true)
            } else if now >= nextPassAt {
                let others = allNames().filter { $0 != potatoHolder }
                if let next = others.randomElement() { broadcastPotato(next, boom: false) }
                nextPassAt = now + Double.random(in: 1.2...3.2)
            }
        }
        // Guess the song
        if let s = guessPauseAt, now >= s { guessPauseAt = nil; pause() }
        if let r = guessResultAt, now >= r { guessResultAt = nil; finishGuessRound() }
        // Party timer
        if let end = partyEndsAt {
            if !timerFadeSent, now >= end - 10 {
                timerFadeSent = true
                setFade(start: hostNow, length: 10, out: true)
            }
            if now >= end {
                partyEndsAt = nil
                pause()
                setFade(start: 0, length: 0, out: false)
                sendBanner("Party's over 🌙")
            }
        }
    }

    func setFade(start: Double, length: Double, out: Bool) {
        fadeEvent = length > 0 ? (start, length, out) : nil
        if role == .host { broadcast(.fade(start: start, length: length, out: out)) }
    }

    // MARK: - Crossfade

    func setTransitions(_ on: Bool) {
        transitionsOn = on
        if role == .host { broadcast(.transitions(on: on)) }
    }

    // MARK: - Soundboard

    func playSFX(_ fx: SoundFX) {
        guard role == .host else { return }
        let at = clockNow() + (peers.isEmpty && webGuests.isEmpty ? 0.05 : 0.45)
        audio.playFX(fx.buffer, atLocal: at)
        broadcast(.sfx(kind: fx.rawValue, at: at))
    }

    // MARK: - Shout-outs

    static var shoutDir: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("shouts", isDirectory: true)
    }

    /// Host: record 5 seconds from the mic, then play it on every phone over the music.
    func recordShout() {
        guard role == .host, !recordingShout else { return }
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async {
                guard let self else { return }
                guard granted else {
                    self.errorMessage = "Allow microphone access for SyncSpeaker in Settings to record shout-outs."
                    return
                }
                self.beginShoutRecording()
            }
        }
    }

    private func beginShoutRecording() {
        let dir = Self.shoutDir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("recording.m4a")
        try? FileManager.default.removeItem(at: url)
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .mixWithOthers])
            try s.setActive(true)
            let rec = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ])
            guard rec.record(forDuration: 5) else { throw NSError(domain: "rec", code: 1) }
            shoutRecorder = rec
            recordingShout = true
            shoutSecondsLeft = 5
            for i in 1...5 {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(i)) { [weak self] in
                    guard let self, self.recordingShout else { return }
                    self.shoutSecondsLeft = 5 - i
                    if i == 5 { self.finishShoutRecording() }
                }
            }
        } catch {
            SyncPlayer.configureSession()
            errorMessage = "Couldn't start recording."
        }
    }

    /// Stop early (tap again) or after 5 s.
    func finishShoutRecording() {
        guard recordingShout, let rec = shoutRecorder else { return }
        rec.stop()
        recordingShout = false
        shoutRecorder = nil
        SyncPlayer.configureSession()
        if isPlaying { scheduleLocal() }

        let id = UUID().uuidString
        let file = "shout-\(id).m4a"
        let dest = Self.shoutDir.appendingPathComponent(file)
        guard (try? FileManager.default.moveItem(at: rec.url, to: dest)) != nil,
              let buf = SyncPlayer.loadFXBuffer(dest), buf.frameLength > 4410 else {
            errorMessage = "The shout-out didn't record. Try again."
            return
        }
        shoutBuffers[id] = buf
        let length = Double(buf.frameLength) / SyncPlayer.fxFormat.sampleRate
        web.setShout((id, dest))
        web.forward(["t": "shoutLoad", "id": id])
        shoutAcks = []
        if let s = session {
            for p in peers.map(\.peer) {
                send(.shoutFile(id: id), to: [p])
                _ = s.sendResource(at: dest, withName: file, toPeer: p, withCompletionHandler: nil)
            }
        }
        pendingShout = (id, length, clockNow() + 5)
    }

    private func fireShout(_ id: String, length: Double) {
        guard let buf = shoutBuffers[id] else { return }
        let at = clockNow() + 0.8
        broadcast(.shout(id: id, at: at, length: length))
        audio.playFX(buf, atLocal: at)
        duckUntil = at + length
    }

    func receivedShoutFile(_ name: String, at url: URL?) {
        guard role == .guest, let url else { return }
        let id = String(name.dropFirst("shout-".count).dropLast(".m4a".count))
        guard let buf = SyncPlayer.loadFXBuffer(url) else { return }
        shoutBuffers[id] = buf
        if let host = connectedHost { send(.shoutReady(id: id), to: [host]) }
    }

    // MARK: - Freeze dance

    func setFrozen(_ on: Bool) {
        frozen = on
        if role == .host { broadcast(.freeze(on: on)) }
    }

    func startFreezeDance() {
        guard role == .host, track != nil else { return }
        stopOtherGames()
        freezeGameOn = true
        nextFreezeAt = clockNow() + Double.random(in: 8...15)
        if !isPlaying { play() }
        sendBanner("Freeze dance! 🧊 When the music stops, FREEZE")
    }

    func stopFreezeDance() {
        freezeGameOn = false
        nextFreezeAt = nil; unfreezeAt = nil
        if frozen { setFrozen(false); play() }
    }

    // MARK: - Hot potato

    func broadcastPotato(_ holder: String, boom: Bool) {
        potatoHolder = holder.isEmpty ? nil : holder
        potatoBoom = boom
        if role == .host { broadcast(.potato(holder: holder, boom: boom)) }
        if boom { clearPotatoLater() }
    }

    private func clearPotatoLater() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, self.potatoBoom else { return }
            self.potatoBoom = false
            self.potatoHolder = nil
        }
    }

    func startHotPotato() {
        guard role == .host, track != nil else { return }
        let names = allNames()
        guard names.count >= 2 else {
            errorMessage = "Hot potato needs at least 2 phones in the party."
            return
        }
        stopOtherGames()
        potatoOn = true
        broadcastPotato(names.randomElement()!, boom: false)
        nextPassAt = clockNow() + Double.random(in: 1.5...3)
        boomAt = clockNow() + Double.random(in: 18...40)
        if !isPlaying { play() }
    }

    func stopHotPotato() {
        guard potatoOn || potatoHolder != nil else { return }
        potatoOn = false
        broadcastPotato("", boom: false)
    }

    // MARK: - Spotlight

    func spotlight() {
        guard role == .host, let pick = allNames().randomElement() else { return }
        showSpotlight(pick)
        broadcast(.spotlight(name: pick))
    }

    func showSpotlight(_ name: String) {
        spotlightName = name
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            if self?.spotlightName == name { self?.spotlightName = nil }
        }
    }

    // MARK: - Guess the song

    func startGuessRound() {
        guard role == .host, let t = track, trackReady, guessRound == nil else { return }
        var pool = queue.map(\.name) + history.map(\.name)
        pool = Array(Set(pool.filter { $0 != t.name }))
        guard pool.count >= 1 else {
            errorMessage = "Add a few more songs to the queue first, so there are wrong answers to pick from."
            return
        }
        stopOtherGames()
        let choices = ([t.name] + pool.shuffled().prefix(3)).shuffled()
        guessCounter += 1
        let at = clockNow() + 2
        let ends = at + 10
        guessAnswerName = t.name
        guessWinner = nil
        guessResult = nil
        guessRound = GuessRound(round: guessCounter, choices: Array(choices), at: at, ends: ends)
        broadcast(.guess(round: guessCounter, choices: Array(choices), at: at, ends: ends))
        let pos = duration * Double.random(in: 0.15...0.7)
        startTimeline(id: t.id, at: at, position: pos)
        broadcast(.play(id: t.id, at: at, position: pos))
        guessPauseAt = at + 8
        guessResultAt = ends
    }

    func answerGuess(_ choice: String) {
        guard var r = guessRound, r.myChoice == nil else { return }
        r.myChoice = choice
        guessRound = r
        if role == .host {
            recordAnswer(round: r.round, choice: choice, from: myName)
        } else if let host = connectedHost {
            send(.answer(round: r.round, choice: choice, from: myName), to: [host])
        }
    }

    func recordAnswer(round: Int, choice: String, from: String) {
        guard role == .host, round == guessCounter, guessResultAt != nil,
              guessWinner == nil, choice == guessAnswerName else { return }
        guessWinner = from
    }

    private func finishGuessRound() {
        let winner = guessWinner ?? ""
        if !winner.isEmpty { scores[winner, default: 0] += 1 }
        broadcast(.guessResult(round: guessCounter, answer: guessAnswerName, winner: winner, scores: scores))
        showGuessResult(answer: guessAnswerName, winner: winner)
    }

    func showGuessResult(answer: String, winner: String) {
        guessRound = nil
        let r = GuessResult(answer: answer, winner: winner)
        guessResult = r
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            if self?.guessResult == r { self?.guessResult = nil }
        }
    }

    private func stopOtherGames() {
        if freezeGameOn { stopFreezeDance() }
        if potatoOn { stopHotPotato() }
    }

    // MARK: - Mic auto-sync

    /// Host: every guest listens to the host's clicks, then to its own, and corrects its timing.
    func startAutoSync() {
        guard role == .host, !peers.isEmpty, !calibrating else { return }
        if isPlaying { pause() }
        let order = peers.map(\.name)
        let start = clockNow() + 2.5
        calibrating = true
        calibrationResults = [:]
        calibrationMessage = "Listening… keep the room quiet for a few seconds"
        broadcast(.calibrate(start: start, order: order))
        for k in 0..<6 { audio.playFX(SoundFX.click.buffer, atLocal: start + Double(k) * 0.5) }
        let total = 3.5 + Double(order.count) * 1.6 + 3
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5 + total) { [weak self] in
            guard let self, self.calibrating else { return }
            self.calibrating = false
            let done = self.calibrationResults.count
            self.calibrationMessage = "Auto-sync done: \(done) of \(order.count) phones adjusted."
        }
    }

    func guestCalibrate(start: Double, order: [String]) {
        guard role == .guest, let idx = order.firstIndex(of: myName) else { return }
        let session = AVAudioSession.sharedInstance()
        guard session.recordPermission == .granted else {
            session.requestRecordPermission { _ in }
            calibrationMessage = "Allow the microphone, then ask the host to run auto-sync again."
            return
        }
        let rec = MicRecorder()
        do { try rec.start() } catch {
            calibrationMessage = "Couldn't use the microphone."
            return
        }
        mic = rec
        calibrating = true
        calibrationMessage = "Auto-syncing… stay quiet"
        let off = offset
        let hostClicks = (0..<6).map { start + Double($0) * 0.5 - off }            // local times
        let selfStart = start + 3.5 + Double(idx) * 1.6 - off
        let selfClicks = (0..<3).map { selfStart + Double($0) * 0.45 }
        for t in selfClicks { audio.playFX(SoundFX.click.buffer, atLocal: t) }
        let doneAt = selfClicks.last! + 0.6
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.5, doneAt - clockNow())) { [weak self] in
            guard let self else { return }
            let hostErr = hostClicks.compactMap { e in rec.onset(from: e - 0.15, to: e + 0.35).map { $0 - e } }
            let selfErr = selfClicks.compactMap { e in rec.onset(from: e - 0.15, to: e + 0.35).map { $0 - e } }
            rec.stop()
            self.mic = nil
            self.calibrating = false
            guard hostErr.count >= 2, selfErr.count >= 2,
                  let h = median(hostErr), let me = median(selfErr) else {
                self.calibrationMessage = "Couldn't hear the clicks clearly. Move the phones closer and try again."
                return
            }
            // Positive = the host comes out later than this phone, so this phone should play later.
            let shiftMs = Int(((h - me) * 1000).rounded())
            self.nudgeMs = Double(min(max(-shiftMs, -250), 250))
            self.calibrationMessage = "Auto-synced: \(self.nudgeMs >= 0 ? "+" : "")\(Int(self.nudgeMs)) ms"
            if let host = self.connectedHost { self.send(.calibrated(ms: Int(self.nudgeMs), from: self.myName), to: [host]) }
            if self.isPlaying { self.scheduleLocal() }
        }
    }

    // MARK: - Party timer

    func setPartyTimer(minutes: Int?) {
        guard role == .host else { return }
        timerFadeSent = false
        if let m = minutes { partyEndsAt = clockNow() + Double(m) * 60 } else { partyEndsAt = nil }
        if minutes == nil, fadeEvent != nil { setFade(start: 0, length: 0, out: false) }
    }

    // MARK: - History

    static var historyDir: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("history", isDirectory: true)
    }

    func addToHistory(name: String, fileURL: URL?, youtubeID: String?) {
        var kept: URL?
        if let fileURL {
            let dir = Self.historyDir
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let ext = fileURL.pathExtension.isEmpty ? "m4a" : fileURL.pathExtension
            let dest = dir.appendingPathComponent("\(UUID().uuidString).\(ext)")
            if (try? FileManager.default.copyItem(at: fileURL, to: dest)) != nil { kept = dest }
        }
        history.removeAll { $0.name == name }
        history.insert(HistoryItem(name: name, url: kept, youtubeID: youtubeID), at: 0)
        while history.count > 25 {
            if let u = history.removeLast().url { try? FileManager.default.removeItem(at: u) }
        }
    }

    func requeue(_ item: HistoryItem) {
        guard role == .host else { return }
        if let vid = item.youtubeID {
            queueYouTube(vid, title: item.name, by: nil)
            return
        }
        guard let u = item.url else { return }
        let dir = Self.queueDir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent("\(UUID().uuidString).\(u.pathExtension)")
        guard (try? FileManager.default.copyItem(at: u, to: dest)) != nil else { return }
        queue.append(QueuedSong(name: item.name, url: dest))
        updateRemoteAvailability()
        if track == nil { advance(autoplay: false) }
    }

    func clearExtras() {
        fxTimer?.invalidate(); fxTimer = nil
        audio.stopFX()
        audio.musicGain = 1
        transitionsOn = false
        fadeEvent = nil
        duckUntil = 0
        if recordingShout { shoutRecorder?.stop(); recordingShout = false; shoutRecorder = nil }
        shoutBuffers = [:]; shoutAcks = []; pendingShout = nil
        try? FileManager.default.removeItem(at: Self.shoutDir)
        freezeGameOn = false; frozen = false; nextFreezeAt = nil; unfreezeAt = nil
        potatoOn = false; potatoHolder = nil; potatoBoom = false
        spotlightName = nil
        guessRound = nil; guessResult = nil; scores = [:]; guessPauseAt = nil; guessResultAt = nil
        if let m = mic { m.stop(); mic = nil }
        calibrating = false; calibrationMessage = nil; calibrationResults = [:]
        partyEndsAt = nil
        for h in history { if let u = h.url { try? FileManager.default.removeItem(at: u) } }
        history = []
    }

    // MARK: - Messages for the new features. Returns true if handled.

    func handleExtra(_ msg: Wire, from peer: MCPeerID) -> Bool {
        switch (role, msg) {
        case (.guest, .sfx(let kind, let at)):
            if let fx = SoundFX(rawValue: kind) { audio.playFX(fx.buffer, atLocal: at - offset) }
        case (.guest, .shoutFile):
            break   // the file itself arrives as a resource
        case (.host, .shoutReady):
            shoutAcks.insert(peer)
        case (.guest, .shout(let id, let at, let length)):
            if let buf = shoutBuffers[id] {
                audio.playFX(buf, atLocal: at - offset)
                duckUntil = at - offset + length
            }
        case (.guest, .transitions(let on)):
            transitionsOn = on
        case (.guest, .fade(let start, let length, let out)):
            fadeEvent = length > 0 ? (start, length, out) : nil
        case (.guest, .freeze(let on)):
            frozen = on
        case (.guest, .potato(let holder, let boom)):
            broadcastPotato(holder, boom: boom)
        case (.guest, .spotlight(let name)):
            showSpotlight(name)
        case (.guest, .guess(let round, let choices, let at, let ends)):
            guessResult = nil
            guessRound = GuessRound(round: round, choices: choices, at: at, ends: ends)
        case (.host, .answer(let round, let choice, let from)):
            recordAnswer(round: round, choice: choice, from: from)
        case (.guest, .guessResult(_, let answer, let winner, let s)):
            scores = s
            showGuessResult(answer: answer, winner: winner)
        case (.guest, .calibrate(let start, let order)):
            guestCalibrate(start: start, order: order)
        case (.host, .calibrated(let ms, let from)):
            calibrationResults[from] = ms
        default:
            return false
        }
        return true
    }
}

extension PartySession {
    /// 16 bars (0...1) for the visualizer.
    func spectrum() -> [Double] {
        guard isYouTube else { return audio.spectrum() }
        // YouTube audio can't be analyzed, so animate bars from the beat pulse.
        let l = level()
        let t = timelinePosition()
        return (0..<16).map { i in
            let wobble = 0.15 * sin(t * 3 + Double(i) * 0.9)
            return max(0, min(1, l * (1 - Double(i) * 0.035) + wobble))
        }
    }
}
