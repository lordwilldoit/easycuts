import Foundation
import MultipeerConnectivity
import UIKit
import MediaPlayer
import AVFoundation

enum Role { case none, host, guest }

struct TrackInfo: Equatable {
    let id: String
    let name: String
    let fileName: String
    var youtubeID: String? = nil
}

struct PeerRow: Identifiable {
    let peer: MCPeerID
    var id: MCPeerID { peer }
    var name: String { peer.displayName }
    var sendProgress: Progress?
    var readyTrackID: String?
    var rttMs: Int?
    var pan: Double = 0
}

struct QueuedSong: Identifiable {
    let id = UUID()
    let name: String
    let url: URL?
    var by: String? = nil
    var youtubeID: String? = nil
}

struct Banner: Equatable {
    let id = UUID()
    let text: String
    let from: String
}

struct Reaction: Identifiable {
    let id = UUID()
    let emoji: String
    let from: String
    let x: Double
    let born = Date()
}

/// Runs a party: one host phone keeps the timeline, guests copy it.
/// All play/pause commands carry a moment on the host's clock; each guest
/// converts that to its own clock with an NTP-style offset estimate.
final class PartySession: NSObject, ObservableObject {
    static let serviceType = "syncspkr"
    static let maxGuests = 7   // MCSession allows 8 phones including the host

    @Published var displayName: String {
        didSet { UserDefaults.standard.set(displayName, forKey: "name") }
    }
    @Published private(set) var role: Role = .none
    @Published private(set) var peers: [PeerRow] = []
    @Published private(set) var foundHosts: [MCPeerID] = []
    @Published private(set) var connectedHost: MCPeerID?
    @Published private(set) var connectingTo: MCPeerID?
    @Published private(set) var track: TrackInfo?
    @Published private(set) var trackReady = false
    @Published private(set) var receiveProgress: Double?
    @Published private(set) var isPlaying = false
    /// Last known position; views read livePosition() on their own schedule instead.
    private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var linkMs: Int?
    @Published var volume: Double = 1 { didSet { applyVolume() } }
    /// Host-controlled volume for every phone (0...1), multiplied with each phone's own.
    @Published private(set) var masterVolume: Double = 1
    @Published private(set) var skipVotes = 0
    @Published private(set) var skipNeeded = 2
    @Published private(set) var iVotedSkip = false
    /// Host-clock time the countdown lands, while one is showing.
    @Published private(set) var countdownAt: Double?
    @Published private(set) var banner: Banner?
    @Published private(set) var lightTheme = 0
    @Published private(set) var waveOn = true
    @Published private(set) var seatIndex = 0
    @Published private(set) var seatTotal = 1
    @Published var vibrateOnBeat = false
    @Published private(set) var requestStatus: String?
    @Published private(set) var soundPreset: SoundPreset = .flat
    /// The YouTube player, shown in the now-playing card for YouTube tracks.
    let youtube = YouTubeEngine()
    /// Lets phones without the app join from a browser.
    let web = WebServer()
    @Published private(set) var webGuests: [String] = []
    @Published private(set) var webURL: String?

    // MARK: Fades, sound effects, shout-outs
    @Published var transitionsOn = false
    var fadeEvent: (start: Double, length: Double, out: Bool)?
    var duckUntil: Double = 0
    var fxTimer: Timer?
    var lastAppliedFade: Double = 1
    @Published var recordingShout = false
    @Published var shoutSecondsLeft = 0
    var shoutRecorder: AVAudioRecorder?
    var shoutBuffers: [String: AVAudioPCMBuffer] = [:]
    var shoutAcks = Set<MCPeerID>()
    var pendingShout: (id: String, length: Double, deadline: Double)?

    // MARK: Games
    @Published var freezeGameOn = false
    @Published var frozen = false
    var nextFreezeAt: Double?
    var unfreezeAt: Double?
    @Published var potatoOn = false
    @Published var potatoHolder: String?
    @Published var potatoBoom = false
    var nextPassAt: Double = 0
    var boomAt: Double = 0
    @Published var spotlightName: String?
    @Published var guessRound: GuessRound?
    @Published var guessResult: GuessResult?
    @Published var scores: [String: Int] = [:]
    var guessCounter = 0
    var guessAnswerName = ""
    var guessWinner: String?
    var guessPauseAt: Double?
    var guessResultAt: Double?

    // MARK: Auto-sync, party timer, history
    @Published var calibrating = false
    @Published var calibrationResults: [String: Int] = [:]
    @Published var calibrationMessage: String?
    var mic: MicRecorder?
    @Published var partyEndsAt: Double?
    var timerFadeSent = false
    @Published var history: [HistoryItem] = []
    var isYouTube: Bool { track?.youtubeID != nil }
    /// Positive = this phone plays a little earlier.
    @Published var nudgeMs: Double = 0
    @Published var errorMessage: String?
    /// Host: songs waiting to play after the current one.
    @Published var queue: [QueuedSong] = []
    /// This phone's speaker side: -1 left, 0 both, 1 right.
    @Published private(set) var myPan: Double = 0
    @Published private(set) var lightShowOn = false
    /// Flash this phone's flashlight on the beat during the light show.
    @Published var strobe = false { didSet { if !strobe { torch.off() } } }
    @Published private(set) var reactions: [Reaction] = []

    var myPeer = MCPeerID(displayName: "iPhone")
    var session: MCSession?
    var advertiser: MCNearbyServiceAdvertiser?
    var browser: MCNearbyServiceBrowser?
    let audio = SyncPlayer()
    let clock = ClockEstimator()
    var pingTimer: Timer?
    var uiTimer: Timer?
    var receivingProgress: Progress?
    var pingTicks = 0
    let torch = Torch()
    var autoPlayDeadline: Double?
    var lastHeal: Double = 0
    var healMisses = 0
    var skipVoters = Set<MCPeerID>()
    var pendingRequests: [String: (name: String, from: String)] = [:]
    var remoteTargets: [Any] = []
    let haptic = UIImpactFeedbackGenerator(style: .heavy)
    var torchAvailable: Bool { torch.available }

    // The shared timeline, in host-clock seconds.
    var anchorHost: Double = 0
    var anchorPos: Double = 0
    var pausedPos: Double = 0
    var pendingPlay: (id: String, at: Double, position: Double)?

    var offset: Double { role == .host ? 0 : (clock.estimate?.offset ?? 0) }
    var hostNow: Double { clockNow() + offset }
    var hostLead: Double { peers.isEmpty ? 0.15 : 1.0 }

    static var tracksDir: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("tracks", isDirectory: true)
    }

    static var queueDir: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("queue", isDirectory: true)
    }

    override init() {
        displayName = UserDefaults.standard.string(forKey: "name") ?? "iPhone \(Int.random(in: 100...999))"
        super.init()
        audio.onFinish = { [weak self] in
            guard let self else { return }
            // Follow the shared timeline, not this phone's player, to decide the song is over.
            if self.timelinePosition() >= self.duration - 1.5 { self.trackEnded() } else { self.scheduleLocal() }
        }
        audio.onRouteRestart = { [weak self] in self?.scheduleLocal() }
        youtube.onReady = { [weak self] in self?.youTubeReady() }
        youtube.onEnded = { [weak self] in
            guard let self, self.isYouTube, self.isPlaying else { return }
            self.trackEnded()
        }
        youtube.onError = { [weak self] msg in self?.errorMessage = msg }
        web.snapshot = { [weak self] in self?.webSnapshot() ?? [:] }
        web.onGuestsChanged = { [weak self] names in self?.webGuests = names }
        web.onAnswer = { [weak self] round, choice, name in self?.recordAnswer(round: round, choice: choice, from: name) }
        web.onReaction = { [weak self] emoji, from in
            guard let self, self.role == .host else { return }
            self.addReaction(emoji, from: from)
            self.broadcast(.react(emoji: emoji, from: from))
        }
        youtube.expectedPosition = { [weak self] in
            guard let self, self.isPlaying, self.isYouTube else { return nil }
            return self.timelinePosition() + self.nudgeMs / 1000
        }
    }

    // MARK: - Starting and leaving

    func makePeerID() -> MCPeerID {
        var n = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if n.isEmpty { n = "iPhone" }
        while n.utf8.count > 63 { n.removeLast() }
        if myPeer.displayName != n { myPeer = MCPeerID(displayName: n) }
        return myPeer
    }

    func newSession() -> MCSession {
        let s = MCSession(peer: makePeerID(), securityIdentity: nil, encryptionPreference: .none)
        s.delegate = self
        session = s
        return s
    }

    func startHosting() {
        leave()
        SyncPlayer.configureSession()
        _ = newSession()
        let adv = MCNearbyServiceAdvertiser(peer: myPeer, discoveryInfo: nil, serviceType: Self.serviceType)
        adv.delegate = self
        adv.startAdvertisingPeer()
        advertiser = adv
        role = .host
        startWeb()
        setupRemoteControls()
        startUITimer()
        startFXTimer()
        UIApplication.shared.isIdleTimerDisabled = true
    }

    func startJoining() {
        leave()
        SyncPlayer.configureSession()
        _ = newSession()
        let b = MCNearbyServiceBrowser(peer: myPeer, serviceType: Self.serviceType)
        b.delegate = self
        b.startBrowsingForPeers()
        browser = b
        role = .guest
        startUITimer()
        startFXTimer()
        UIApplication.shared.isIdleTimerDisabled = true
    }

    func join(_ host: MCPeerID) {
        guard role == .guest, let s = session, let b = browser else { return }
        connectingTo = host
        b.invitePeer(host, to: s, withContext: nil, timeout: 20)
    }

    func leave() {
        pingTimer?.invalidate(); pingTimer = nil
        uiTimer?.invalidate(); uiTimer = nil
        advertiser?.stopAdvertisingPeer(); advertiser = nil
        browser?.stopBrowsingForPeers(); browser = nil
        session?.delegate = nil
        session?.disconnect()
        session = nil
        audio.unload()
        clock.reset()
        role = .none
        peers = []; foundHosts = []
        connectedHost = nil; connectingTo = nil
        resetTrackState()
        track = nil
        linkMs = nil
        queue = []
        try? FileManager.default.removeItem(at: Self.queueDir)
        autoPlayDeadline = nil
        lightShowOn = false
        strobe = false
        torch.off()
        reactions = []
        myPan = 0
        audio.pan = 0
        masterVolume = 1
        applyVolume()
        skipVoters = []; skipVotes = 0; iVotedSkip = false
        countdownAt = nil
        banner = nil
        lightTheme = 0; waveOn = true
        seatIndex = 0; seatTotal = 1
        pendingRequests = [:]
        requestStatus = nil
        teardownRemoteControls()
        clearExtras()
        web.stop()
        webGuests = []
        webURL = nil
        youtube.stop()
        soundPreset = .flat
        audio.preset = .flat
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func resetTrackState() {
        trackReady = false
        receiveProgress = nil; receivingProgress = nil
        isPlaying = false
        position = 0; duration = 0
        anchorHost = 0; anchorPos = 0; pausedPos = 0
        pendingPlay = nil
    }

    // MARK: - Host controls

    /// Host: add picked songs. If nothing is loaded yet, the first one loads right away.
    func importSongs(from urls: [URL]) {
        guard role == .host else { return }
        let dir = Self.queueDir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension.lowercased()
            let dest = dir.appendingPathComponent("\(UUID().uuidString).\(ext)")
            do {
                try FileManager.default.copyItem(at: url, to: dest)
                queue.append(QueuedSong(name: url.deletingPathExtension().lastPathComponent, url: dest))
                updateRemoteAvailability()
            } catch {
                errorMessage = "Couldn't add \(url.lastPathComponent)."
            }
        }
        if track == nil { advance(autoplay: false) }
    }

    /// Host: play the next song in the queue now.
    func skipToNext() {
        guard role == .host, !queue.isEmpty else { return }
        advance(autoplay: true)
    }

    func removeFromQueue(_ song: QueuedSong) {
        queue.removeAll { $0.id == song.id }
        if let u = song.url { try? FileManager.default.removeItem(at: u) }
        updateRemoteAvailability()
    }

    func shuffleQueue() { queue.shuffle() }

    func advance(autoplay: Bool) {
        while !queue.isEmpty {
            let next = queue.removeFirst()
            var ok = false
            if let vid = next.youtubeID {
                loadYouTube(vid, title: next.name)
                ok = true
            } else if let u = next.url {
                ok = loadTrack(from: u, name: next.name)
                try? FileManager.default.removeItem(at: u)
            }
            if ok {
                if autoplay {
                    // Wait for every phone to have the song (max 12 s), then play.
                    autoPlayDeadline = clockNow() + 12
                    checkAutoPlay()
                }
                return
            }
        }
    }

    func checkAutoPlay() {
        guard role == .host, let deadline = autoPlayDeadline, let t = track else { return }
        let allReady = trackReady && peers.allSatisfy { $0.readyTrackID == t.id }
        if allReady || clockNow() > deadline {
            autoPlayDeadline = nil
            play()
        }
    }

    @discardableResult
    func loadTrack(from url: URL, name: String) -> Bool {
        autoPlayDeadline = nil
        let id = UUID().uuidString
        let ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension.lowercased()
        let file = "\(id).\(ext)"
        let dir = Self.tracksDir
        let dest = dir.appendingPathComponent(file)
        audio.unload()
        youtube.stop()
        do {
            try? FileManager.default.removeItem(at: dir)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: url, to: dest)
            try audio.load(dest)
        } catch {
            errorMessage = "Couldn't play \(name). Try an MP3, M4A or WAV file."
            track = nil
            resetTrackState()
            broadcast(.stop)
            return false
        }
        resetTrackState()
        track = TrackInfo(id: id, name: name, fileName: file)
        trackReady = true
        duration = audio.duration
        web.setSong((id, dest, mimeType(forExtension: ext)))
        addToHistory(name: name, fileURL: dest, youtubeID: nil)
        if let t = track { web.forward(webTrack(t)) }
        for i in peers.indices { peers[i].readyTrackID = nil }
        for p in peers.map(\.peer) { sendTrack(to: p) }
        skipVoters = []
        broadcastVotes()
        updateRemoteAvailability()
        updateNowPlaying()
        return true
    }

    // MARK: - YouTube

    /// Host: play a YouTube link now, or queue it if something is already loaded.
    func addYouTube(_ link: String, by: String? = nil) {
        guard role == .host, let vid = youTubeID(from: link) else {
            if role == .host { errorMessage = "That doesn't look like a YouTube link." }
            return
        }
        fetchYouTubeTitle(vid) { [weak self] title in
            self?.queueYouTube(vid, title: title ?? "YouTube video", by: by)
        }
    }

    func queueYouTube(_ vid: String, title: String, by: String?) {
        guard role == .host else { return }
        if track == nil {
            loadYouTube(vid, title: title)
        } else {
            queue.append(QueuedSong(name: title, url: nil, by: by, youtubeID: vid))
            updateRemoteAvailability()
            if let by { showBanner("\(by) added a video", from: title) }
        }
    }

    func loadYouTube(_ vid: String, title: String) {
        autoPlayDeadline = nil
        audio.unload()
        try? FileManager.default.removeItem(at: Self.tracksDir)
        resetTrackState()
        let id = UUID().uuidString
        track = TrackInfo(id: id, name: title, fileName: "", youtubeID: vid)
        youtube.load(vid)
        web.setSong(nil)
        addToHistory(name: title, fileURL: nil, youtubeID: vid)
        for i in peers.indices { peers[i].readyTrackID = nil; peers[i].sendProgress = nil }
        broadcast(.youtube(id: id, videoID: vid, title: title))
        skipVoters = []
        broadcastVotes()
        updateRemoteAvailability()
        updateNowPlaying()
    }

    /// Guests: ask the host to play a YouTube link.
    func requestYouTube(_ link: String) {
        guard role == .guest, let host = connectedHost, let vid = youTubeID(from: link) else {
            requestStatus = "That doesn't look like a YouTube link."
            return
        }
        let me = myPeer.displayName
        requestStatus = "Sending the video to the host…"
        fetchYouTubeTitle(vid) { [weak self] title in
            guard let self else { return }
            let name = title ?? "YouTube video"
            self.send(.requestYouTube(videoID: vid, title: name, from: me), to: [host])
            self.requestStatus = "Sent “\(name)” to the host’s queue ✓"
        }
    }

    /// The YouTube player on this phone finished loading the video.
    func youTubeReady() {
        guard let t = track, t.youtubeID != nil else { return }
        trackReady = true
        duration = youtube.duration
        youtube.volume = volume * masterVolume
        if role == .host {
            checkAutoPlay()
        } else if let host = connectedHost {
            send(.ready(id: t.id), to: [host])
        }
        if let p = pendingPlay, p.id == t.id {
            startTimeline(id: p.id, at: p.at, position: p.position)
        } else if !isPlaying {
            youtube.pause(at: pausedPos)
        }
    }

    // MARK: - Sound (EQ)

    /// Host: apply a sound preset on every phone.
    func setSound(_ preset: SoundPreset) {
        soundPreset = preset
        audio.preset = preset
        if role == .host { broadcast(.sound(preset: preset.rawValue)) }
    }

    // MARK: - Browser guests

    func startWeb() {
        do {
            try web.start()
            refreshWebURL()
        } catch {
            webURL = nil
        }
    }

    /// Re-read this phone's address (after switching Wi-Fi or turning on the hotspot).
    func refreshWebURL() {
        guard web.isRunning, let ip = localIPAddress() else { webURL = nil; return }
        webURL = "http://\(ip):\(WebServer.httpPort)"
    }

    func webTrack(_ t: TrackInfo) -> [String: Any] {
        ["t": "track", "id": t.id, "name": t.name,
         "kind": t.youtubeID == nil ? "file" : "youtube",
         "videoID": t.youtubeID ?? "", "duration": duration]
    }

    static func gains(_ p: SoundPreset) -> [Double] {
        let g = p.gains
        return [Double(g.low), Double(g.mid), Double(g.high), Double(g.global)]
    }

    /// Everything a browser needs when it first connects.
    func webSnapshot() -> [String: Any] {
        var d: [String: Any] = [
            "t": "state",
            "playing": isPlaying,
            "at": anchorHost,
            "pos": isPlaying ? anchorPos : pausedPos,
            "lightShow": lightShowOn,
            "theme": lightTheme,
            "master": masterVolume,
            "gains": Self.gains(soundPreset),
            "transitions": transitionsOn
        ]
        if let f = fadeEvent { d["fade"] = ["start": f.start, "length": f.length, "out": f.out] }
        if let t = track { d["track"] = webTrack(t) }
        if let c = countdownAt, c > hostNow { d["countdownAt"] = c }
        return d
    }

    func webEvent(for msg: Wire) -> [String: Any]? {
        switch msg {
        case .play(_, let at, let pos): return ["t": "play", "at": at, "pos": pos]
        case .pause(_, let pos): return ["t": "pause", "pos": pos]
        case .stop: return ["t": "stop"]
        case .youtube(let id, let vid, let title):
            return ["t": "track", "id": id, "name": title, "kind": "youtube", "videoID": vid, "duration": 0]
        case .lightShow(let on): return ["t": "lightShow", "on": on]
        case .theme(let index, _): return ["t": "theme", "index": index]
        case .banner(let text, let from): return ["t": "banner", "text": text, "from": from]
        case .react(let emoji, let from): return ["t": "react", "emoji": emoji, "from": from]
        case .countdown(let at): return ["t": "countdown", "at": at]
        case .masterVolume(let v): return ["t": "master", "v": v]
        case .sound(let raw): return ["t": "sound", "gains": Self.gains(SoundPreset(rawValue: raw) ?? .flat)]
        case .sfx(let kind, let at): return ["t": "sfx", "kind": kind, "at": at]
        case .shout(let id, let at, let length): return ["t": "shout", "id": id, "at": at, "length": length]
        case .transitions(let on): return ["t": "transitions", "on": on]
        case .fade(let start, let length, let out): return ["t": "fade", "start": start, "length": length, "out": out]
        case .freeze(let on): return ["t": "freeze", "on": on]
        case .potato(let holder, let boom): return ["t": "potato", "holder": holder, "boom": boom]
        case .spotlight(let name): return ["t": "spotlight", "name": name]
        case .guess(let round, let choices, let at, let ends): return ["t": "guess", "round": round, "choices": choices, "at": at, "ends": ends]
        case .guessResult(_, let answer, let winner, let scores): return ["t": "guessResult", "answer": answer, "winner": winner, "scores": scores]
        default: return nil
        }
    }

    // MARK: - Everyone-volume

    func applyVolume() {
        audio.volume = Float(volume * masterVolume)
        youtube.volume = volume * masterVolume
    }

    /// Host: turn every phone up or down together.
    func setMasterVolume(_ v: Double, broadcastNow: Bool) {
        masterVolume = min(max(v, 0), 1)
        applyVolume()
        if broadcastNow, role == .host { broadcast(.masterVolume(masterVolume)) }
    }

    // MARK: - Vote to skip

    /// Guests: vote to skip the current song. Host skips once most phones agree.
    func voteSkip() {
        guard role == .guest, let t = track, let host = connectedHost, !iVotedSkip else { return }
        iVotedSkip = true
        send(.voteSkip(id: t.id), to: [host])
    }

    func broadcastVotes() {
        guard role == .host else { return }
        skipNeeded = (peers.count + 1) / 2 + 1
        skipVotes = skipVoters.count
        broadcast(.votes(count: skipVotes, needed: skipNeeded))
    }

    // MARK: - Countdown drop

    /// Host: 3-2-1 on every screen, then the song starts together.
    func drop() {
        guard role == .host, let t = track else { return }
        let at = clockNow() + 3.6
        let pos = isPlaying ? 0 : pausedPos
        countdownAt = at
        broadcast(.countdown(at: at))
        startTimeline(id: t.id, at: at, position: pos)
        broadcast(.play(id: t.id, at: at, position: pos))
    }

    /// Seconds until the countdown lands (negative once it has).
    func countdownRemaining() -> Double? {
        guard let at = countdownAt else { return nil }
        return at - hostNow
    }

    // MARK: - Screen messages

    func sendBanner(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard role == .host, !t.isEmpty else { return }
        let me = myPeer.displayName
        showBanner(String(t.prefix(60)), from: me)
        broadcast(.banner(text: String(t.prefix(60)), from: me))
    }

    func showBanner(_ text: String, from: String) {
        let b = Banner(text: text, from: from)
        banner = b
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            if self?.banner == b { self?.banner = nil }
        }
    }

    // MARK: - Light themes and seats

    static let themeNames = ["Rainbow", "Neon", "Fire", "Ocean", "Forest"]

    func setTheme(_ index: Int, wave: Bool) {
        guard role == .host else { return }
        lightTheme = index
        waveOn = wave
        broadcast(.theme(index: index, wave: wave))
    }

    func sendSeats() {
        guard role == .host else { return }
        let total = peers.count + 1
        seatIndex = 0
        seatTotal = total
        for (i, p) in peers.enumerated() { send(.seat(index: i + 1, total: total), to: [p.peer]) }
    }

    // MARK: - Song requests

    /// Guests: send songs from this phone to the host's queue.
    func requestSongs(_ urls: [URL]) {
        guard role == .guest, let s = session, let host = connectedHost else { return }
        let me = myPeer.displayName
        var sent = 0
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension.lowercased()
            let file = "req-\(UUID().uuidString).\(ext)"
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(file)
            guard (try? FileManager.default.copyItem(at: url, to: tmp)) != nil else { continue }
            let name = url.deletingPathExtension().lastPathComponent
            send(.request(name: name, file: file, from: me), to: [host])
            sent += 1
            _ = s.sendResource(at: tmp, withName: file, toPeer: host) { [weak self] err in
                try? FileManager.default.removeItem(at: tmp)
                DispatchQueue.main.async {
                    self?.requestStatus = err == nil ? "Sent “\(name)” to the host’s queue ✓" : "Couldn't send “\(name)”."
                }
            }
        }
        requestStatus = sent > 0 ? "Sending \(sent) song\(sent == 1 ? "" : "s") to the host…" : "Couldn't read that file."
    }

    func receivedRequest(file: String, at url: URL?) {
        guard role == .host else { return }
        let info = pendingRequests.removeValue(forKey: file)
        guard let url else { return }
        let name = info?.name ?? "Requested song"
        queue.append(QueuedSong(name: name, url: url, by: info?.from))
        updateRemoteAvailability()
        if let from = info?.from { showBanner("\(from) added a song", from: name) }
        if track == nil { advance(autoplay: false) }
    }

    // MARK: - Lock screen and Control Center (host)

    func setupRemoteControls() {
        let c = MPRemoteCommandCenter.shared()
        remoteTargets.append(c.playCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { if self?.isPlaying == false { self?.play() } }
            return .success
        })
        remoteTargets.append(c.pauseCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { if self?.isPlaying == true { self?.pause() } }
            return .success
        })
        remoteTargets.append(c.togglePlayPauseCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.togglePlay() }
            return .success
        })
        remoteTargets.append(c.nextTrackCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.skipToNext() }
            return .success
        })
        updateRemoteAvailability()
    }

    func teardownRemoteControls() {
        let c = MPRemoteCommandCenter.shared()
        for t in remoteTargets {
            c.playCommand.removeTarget(t)
            c.pauseCommand.removeTarget(t)
            c.togglePlayPauseCommand.removeTarget(t)
            c.nextTrackCommand.removeTarget(t)
        }
        remoteTargets = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func updateRemoteAvailability() {
        MPRemoteCommandCenter.shared().nextTrackCommand.isEnabled = role == .host && !queue.isEmpty
    }

    func updateNowPlaying() {
        guard role == .host, let t = track else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: t.name,
            MPMediaItemPropertyArtist: "SyncSpeaker party · \(peers.count + 1) phones",
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: timelinePosition(),
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
    }

    // MARK: - Stereo split

    /// Host: set which side a guest plays.
    func setPan(_ pan: Double, for peer: MCPeerID) {
        guard role == .host, let i = peers.firstIndex(where: { $0.peer == peer }) else { return }
        peers[i].pan = pan
        send(.channel(pan: pan), to: [peer])
    }

    /// Host: set which side this phone plays.
    func setMyPan(_ pan: Double) {
        myPan = pan
        audio.pan = Float(pan)
    }

    /// Host: alternate left / right across every phone for a stereo spread.
    func autoStereo() {
        guard role == .host else { return }
        setMyPan(-1)
        for (i, p) in peers.enumerated() { setPan(i % 2 == 0 ? 1 : -1, for: p.peer) }
    }

    func allBothChannels() {
        guard role == .host else { return }
        setMyPan(0)
        for p in peers { setPan(0, for: p.peer) }
    }

    // MARK: - Light show

    func setLightShow(_ on: Bool) {
        guard role == .host else { return }
        lightShowOn = on
        if !on { torch.off() }
        broadcast(.lightShow(on: on))
        if on { broadcast(.theme(index: lightTheme, wave: waveOn)); sendSeats() }
    }

    /// Guests can leave the light show on their own phone.
    func exitLightShowLocally() {
        lightShowOn = false
        torch.off()
    }

    /// Loudness 0...1 of this phone's audio right now.
    func level() -> Double {
        guard isYouTube else { return audio.level() }
        // No access to YouTube's audio, so pulse at ~120 BPM on the shared timeline.
        guard isPlaying else { return 0 }
        let beat = timelinePosition() * 2
        let phase = beat - floor(beat)
        return 0.45 + 0.5 * exp(-phase * 6)
    }

    /// Position on the shared timeline; the same on every phone, so colors match.
    func livePosition() -> Double { timelinePosition() }

    func beat() {
        guard lightShowOn else { return }
        if strobe { torch.flash() }
        if vibrateOnBeat { haptic.impactOccurred() }
    }

    func hostClockNow() -> Double { hostNow }

    // MARK: - Reactions

    func sendReaction(_ emoji: String) {
        let me = myPeer.displayName
        addReaction(emoji, from: me)
        if role == .host {
            broadcast(.react(emoji: emoji, from: me))
        } else if let host = connectedHost {
            send(.react(emoji: emoji, from: me), to: [host])
        }
    }

    func addReaction(_ emoji: String, from: String) {
        let r = Reaction(emoji: emoji, from: from, x: Double.random(in: 0.12...0.88))
        reactions.append(r)
        if reactions.count > 30 { reactions.removeFirst(reactions.count - 30) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.reactions.removeAll { $0.id == r.id }
        }
    }

    func sendTrack(to peer: MCPeerID) {
        guard let s = session, let t = track else { return }
        if let vid = t.youtubeID {
            send(.youtube(id: t.id, videoID: vid, title: t.name), to: [peer])
            return
        }
        send(.track(id: t.id, name: t.name, file: t.fileName), to: [peer])
        let url = Self.tracksDir.appendingPathComponent(t.fileName)
        let prog = s.sendResource(at: url, withName: t.fileName, toPeer: peer) { [weak self] err in
            guard let err else { return }
            DispatchQueue.main.async {
                self?.errorMessage = "Couldn't send the song to \(peer.displayName): \(err.localizedDescription)"
            }
        }
        if let i = peers.firstIndex(where: { $0.peer == peer }) { peers[i].sendProgress = prog }
    }

    func togglePlay() { isPlaying ? pause() : play() }

    func play() {
        guard role == .host, let t = track else { return }
        if pausedPos >= duration - 0.25 { pausedPos = 0 }
        let at = clockNow() + hostLead
        startTimeline(id: t.id, at: at, position: pausedPos)
        broadcast(.play(id: t.id, at: at, position: pausedPos))
    }

    func pause() {
        guard role == .host, let t = track else { return }
        let pos = timelinePosition()
        applyPause(pos)
        broadcast(.pause(id: t.id, position: pos))
    }

    func seek(to pos: Double) {
        guard role == .host, let t = track else { return }
        let p = min(max(0, pos), max(0, duration - 0.25))
        if isPlaying {
            let at = clockNow() + hostLead
            startTimeline(id: t.id, at: at, position: p)
            broadcast(.play(id: t.id, at: at, position: p))
        } else {
            applyPause(p)
            broadcast(.pause(id: t.id, position: p))
        }
    }

    /// Host: make every phone re-lock to the timeline (short gap).
    func resyncEveryone() {
        guard role == .host, isPlaying, let t = track else { return }
        let at = clockNow() + hostLead
        let pos = anchorPos + (at - anchorHost)
        startTimeline(id: t.id, at: at, position: pos)
        broadcast(.play(id: t.id, at: at, position: pos))
    }

    // MARK: - Timeline (both roles)

    func startTimeline(id: String, at: Double, position: Double) {
        anchorHost = at
        anchorPos = position
        isPlaying = true
        guard trackReady, track?.id == id else {
            pendingPlay = (id, at, position)
            return
        }
        pendingPlay = nil
        scheduleLocal()
        updateNowPlaying()
    }

    /// (Re)start this phone's audio on the shared timeline with the latest clock estimate.
    func scheduleLocal() {
        guard isPlaying, trackReady else { return }
        if isYouTube {
            youtube.play(from: anchorPos + nudgeMs / 1000, atLocal: anchorHost - offset)
        } else {
            audio.play(from: anchorPos + nudgeMs / 1000, atLocal: anchorHost - offset)
        }
    }

    /// Re-lock just this phone (after changing the sync nudge, or if it sounds off).
    func resyncThisPhone() { scheduleLocal() }

    func applyPause(_ pos: Double) {
        isPlaying = false
        pendingPlay = nil
        pausedPos = pos
        anchorPos = pos
        position = pos
        if isYouTube { youtube.pause(at: pos) } else { audio.pause(at: pos) }
        updateNowPlaying()
    }

    func timelinePosition() -> Double {
        guard isPlaying else { return pausedPos }
        let now = hostNow
        let pos = now < anchorHost ? anchorPos : anchorPos + (now - anchorHost)
        return min(max(0, pos), duration)
    }

    func trackEnded() {
        isPlaying = false
        pausedPos = 0
        anchorPos = 0
        position = 0
        updateNowPlaying()
        if role == .host, !queue.isEmpty { advance(autoplay: true) }
    }

    // MARK: - Timers

    func startUITimer() {
        uiTimer?.invalidate()
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.uiTick() }
        RunLoop.main.add(t, forMode: .common)
        uiTimer = t
    }

    func uiTick() {
        if isPlaying { position = timelinePosition() }
        if let c = countdownAt, hostNow > c + 1.5 { countdownAt = nil }
        // Self-heal: if this phone should be playing but its audio stopped, restart it on the timeline.
        if isPlaying, trackReady, !isYouTube, hostNow > anchorHost + 0.5,
           timelinePosition() < duration - 1.5, !audio.isRendering {
            healMisses += 1
            // Only restart if the sound has really been stopped for a moment (two checks in a row).
            if healMisses >= 2, clockNow() - lastHeal > 3 {
                healMisses = 0
                lastHeal = clockNow()
                scheduleLocal()
            }
        } else {
            healMisses = 0
        }
        if let p = receivingProgress { receiveProgress = p.fractionCompleted }
        if role == .host, peers.contains(where: { $0.sendProgress != nil }) { objectWillChange.send() }
        checkAutoPlay()
    }

    func startPinging() {
        pingTimer?.invalidate()
        pingTicks = 0
        clock.reset()
        let t = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.pingTick() }
        RunLoop.main.add(t, forMode: .common)
        pingTimer = t
    }

    func pingTick() {
        guard let host = connectedHost else { return }
        pingTicks += 1
        // A fast burst of 40 pings to lock on, then one per second.
        guard pingTicks <= 40 || pingTicks % 20 == 0 else { return }
        send(.ping(t0: clockNow()), to: [host], reliable: false)
        if pingTicks % 20 == 0, let est = clock.estimate {
            let ms = Int((est.rtt * 1000).rounded())
            linkMs = ms
            send(.report(rttMs: ms), to: [host])
        }
    }

    // MARK: - Sending

    func send(_ msg: Wire, to targets: [MCPeerID], reliable: Bool = true) {
        guard let s = session, !targets.isEmpty, let d = msg.encoded() else { return }
        try? s.send(d, toPeers: targets, with: reliable ? .reliable : .unreliable)
    }

    func broadcast(_ msg: Wire) {
        if role == .host, let event = webEvent(for: msg) { web.forward(event) }
        guard let s = session else { return }
        send(msg, to: s.connectedPeers)
    }

    // MARK: - Handling messages (main thread)

    func handle(_ msg: Wire, from peer: MCPeerID) {
        if handleExtra(msg, from: peer) { return }
        switch (role, msg) {
        case (.host, .ready(let id)):
            guard let i = peers.firstIndex(where: { $0.peer == peer }) else { return }
            peers[i].readyTrackID = id
            peers[i].sendProgress = nil
            guard track?.id == id else { return }
            if autoPlayDeadline != nil { checkAutoPlay(); return }
            // Late joiner: hand over the live timeline; it skips ahead to catch up.
            if isPlaying {
                send(.play(id: id, at: anchorHost, position: anchorPos), to: [peer])
            } else {
                send(.pause(id: id, position: pausedPos), to: [peer])
            }

        case (.host, .voteSkip(let id)):
            guard track?.id == id else { return }
            skipVoters.insert(peer)
            broadcastVotes()
            if skipVotes >= skipNeeded, !queue.isEmpty {
                showBanner("Skipped by vote", from: "")
                skipToNext()
            }

        case (.host, .request(let name, let file, let from)):
            pendingRequests[file] = (name, from)

        case (.guest, .votes(let count, let needed)):
            skipVotes = count
            skipNeeded = needed

        case (.guest, .countdown(let at)):
            countdownAt = at

        case (.guest, .banner(let text, let from)):
            showBanner(text, from: from)

        case (.guest, .theme(let index, let wave)):
            lightTheme = index
            waveOn = wave

        case (.guest, .seat(let index, let total)):
            seatIndex = index
            seatTotal = total

        case (.guest, .masterVolume(let v)):
            setMasterVolume(v, broadcastNow: false)

        case (.host, .react(let emoji, let from)):
            addReaction(emoji, from: from)
            web.forward(["t": "react", "emoji": emoji, "from": from])
            if let s = session {
                send(.react(emoji: emoji, from: from), to: s.connectedPeers.filter { $0 != peer })
            }

        case (.guest, .react(let emoji, let from)):
            addReaction(emoji, from: from)

        case (.guest, .channel(let pan)):
            myPan = pan
            audio.pan = Float(pan)

        case (.guest, .lightShow(let on)):
            lightShowOn = on
            if !on { torch.off() }

        case (.host, .report(let ms)):
            if let i = peers.firstIndex(where: { $0.peer == peer }) { peers[i].rttMs = ms }

        case (.guest, .youtube(let id, let vid, let title)):
            iVotedSkip = false
            skipVotes = 0
            audio.unload()
            resetTrackState()
            track = TrackInfo(id: id, name: title, fileName: "", youtubeID: vid)
            youtube.load(vid)

        case (.guest, .sound(let raw)):
            setSound(SoundPreset(rawValue: raw) ?? .flat)

        case (.host, .requestYouTube(let vid, let title, let from)):
            queueYouTube(vid, title: title, by: from)

        case (.guest, .track(let id, let name, let file)):
            iVotedSkip = false
            skipVotes = 0
            youtube.stop()
            audio.unload()
            resetTrackState()
            track = TrackInfo(id: id, name: name, fileName: file)

        case (.guest, .play(let id, let at, let pos)):
            startTimeline(id: id, at: at, position: pos)

        case (.guest, .pause(_, let pos)):
            applyPause(pos)

        case (.guest, .stop):
            youtube.stop()
            audio.unload()
            resetTrackState()
            track = nil

        default:
            break
        }
    }

    func finishedReceiving(_ name: String, at url: URL?, error: Error?) {
        receivingProgress = nil
        receiveProgress = nil
        guard role == .guest, let t = track, t.fileName == name else { return }
        guard let url else {
            errorMessage = "The song didn't come through. Ask the host to pick it again."
            return
        }
        do {
            try audio.load(url)
        } catch {
            errorMessage = "This phone couldn't play that song file."
            return
        }
        trackReady = true
        duration = audio.duration
        if let host = connectedHost { send(.ready(id: t.id), to: [host]) }
        if let p = pendingPlay, p.id == t.id {
            startTimeline(id: p.id, at: p.at, position: p.position)
        } else if !isPlaying {
            audio.pause(at: pausedPos)
        }
    }

    func hostLost(wasConnected: Bool) {
        pingTimer?.invalidate(); pingTimer = nil
        audio.unload()
        youtube.stop()
        clock.reset()
        resetTrackState()
        track = nil
        linkMs = nil
        connectedHost = nil
        connectingTo = nil
        errorMessage = wasConnected ? "Lost the connection to the host." : "Couldn't connect to that phone. Try again."
        // Fresh session and browse again.
        session?.delegate = nil
        session?.disconnect()
        _ = newSession()
        foundHosts = []
        browser?.stopBrowsingForPeers()
        browser?.startBrowsingForPeers()
    }
}

// MARK: - MCSessionDelegate

extension PartySession: MCSessionDelegate {
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        DispatchQueue.main.async { [weak self] in
            guard let self, session === self.session else { return }
            switch state {
            case .connected:
                if self.role == .host {
                    if !self.peers.contains(where: { $0.peer == peerID }) {
                        self.peers.append(PeerRow(peer: peerID))
                    }
                    self.sendTrack(to: peerID)
                    if self.lightShowOn { self.send(.lightShow(on: true), to: [peerID]) }
                    self.send(.theme(index: self.lightTheme, wave: self.waveOn), to: [peerID])
                    if self.transitionsOn { self.send(.transitions(on: true), to: [peerID]) }
                    if let f = self.fadeEvent { self.send(.fade(start: f.start, length: f.length, out: f.out), to: [peerID]) }
                    if self.soundPreset != .flat { self.send(.sound(preset: self.soundPreset.rawValue), to: [peerID]) }
                    if self.masterVolume < 1 { self.send(.masterVolume(self.masterVolume), to: [peerID]) }
                    self.sendSeats()
                    self.broadcastVotes()
                } else if self.role == .guest {
                    self.connectedHost = peerID
                    self.connectingTo = nil
                    self.browser?.stopBrowsingForPeers()
                    self.startPinging()
                }
            case .notConnected:
                if self.role == .host {
                    self.peers.removeAll { $0.peer == peerID }
                    self.skipVoters.remove(peerID)
                    self.sendSeats()
                    self.broadcastVotes()
                } else if self.role == .guest,
                          peerID == self.connectedHost || peerID == self.connectingTo {
                    self.hostLost(wasConnected: peerID == self.connectedHost)
                }
            case .connecting:
                break
            @unknown default:
                break
            }
        }
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        let t1 = clockNow()
        guard let msg = Wire.decode(data) else { return }
        switch msg {
        case .ping(let t0):
            // Answer immediately, off the main thread, for the tightest timing.
            if let d = Wire.pong(t0: t0, host: clockNow()).encoded() {
                try? session.send(d, toPeers: [peerID], with: .unreliable)
            }
            return
        case .pong(let t0, let host):
            clock.add(t0: t0, host: host, t1: t1)
            return
        default:
            break
        }
        DispatchQueue.main.async { [weak self] in self?.handle(msg, from: peerID) }
    }

    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}

    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {
        if resourceName.hasPrefix("req-") || resourceName.hasPrefix("shout-") { return }
        DispatchQueue.main.async { [weak self] in
            self?.receivingProgress = progress
            self?.receiveProgress = 0
        }
    }

    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {
        // The temp file is deleted when this returns, so move it now.
        if resourceName.hasPrefix("shout-") {
            var dest: URL?
            if error == nil, let localURL {
                let dir = Self.shoutDir
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let d = dir.appendingPathComponent(resourceName)
                try? FileManager.default.removeItem(at: d)
                if (try? FileManager.default.moveItem(at: localURL, to: d)) != nil { dest = d }
            }
            DispatchQueue.main.async { [weak self] in self?.receivedShoutFile(resourceName, at: dest) }
            return
        }
        if resourceName.hasPrefix("req-") {
            var dest: URL?
            if error == nil, let localURL {
                let dir = Self.queueDir
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let d = dir.appendingPathComponent(resourceName)
                if (try? FileManager.default.moveItem(at: localURL, to: d)) != nil { dest = d }
            }
            DispatchQueue.main.async { [weak self] in self?.receivedRequest(file: resourceName, at: dest) }
            return
        }
        var dest: URL?
        if error == nil, let localURL {
            let dir = Self.tracksDir
            try? FileManager.default.removeItem(at: dir)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let d = dir.appendingPathComponent(resourceName)
            if (try? FileManager.default.moveItem(at: localURL, to: d)) != nil { dest = d }
        }
        DispatchQueue.main.async { [weak self] in
            self?.finishedReceiving(resourceName, at: dest, error: error)
        }
    }
}

// MARK: - Finding each other

extension PartySession: MCNearbyServiceAdvertiserDelegate {
    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID, withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.role == .host, let s = self.session,
                  s.connectedPeers.count < Self.maxGuests else {
                invitationHandler(false, nil)
                return
            }
            invitationHandler(true, s)
        }
    }

    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        DispatchQueue.main.async { [weak self] in
            self?.errorMessage = "Couldn't start hosting. Check that Local Network is allowed for SyncSpeaker in Settings."
        }
    }
}

extension PartySession: MCNearbyServiceBrowserDelegate {
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.role == .guest else { return }
            if !self.foundHosts.contains(peerID) { self.foundHosts.append(peerID) }
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        DispatchQueue.main.async { [weak self] in
            self?.foundHosts.removeAll { $0 == peerID }
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        DispatchQueue.main.async { [weak self] in
            self?.errorMessage = "Couldn't search for hosts. Check that Local Network is allowed for SyncSpeaker in Settings."
        }
    }
}
