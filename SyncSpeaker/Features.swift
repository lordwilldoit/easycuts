import SwiftUI
import UIKit
import Combine
import MultipeerConnectivity

func sideName(_ pan: Double) -> String {
    pan < -0.5 ? "Left speaker" : pan > 0.5 ? "Right speaker" : "Both channels"
}

// MARK: - Queue

struct QueueCard: View {
    @EnvironmentObject var party: PartySession
    let onAdd: () -> Void
    @State private var ytSheet = false

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Up next").font(.headline)
                    Spacer()
                    if party.queue.count > 1 {
                        Button { party.shuffleQueue() } label: {
                            Image(systemName: "shuffle")
                        }
                    }
                }
                if party.queue.isEmpty {
                    Text("Nothing queued. Add songs and they'll play one after another on every phone.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(party.queue.enumerated()), id: \.element.id) { i, song in
                    HStack(spacing: 12) {
                        Text("\(i + 1)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 18)
                        if song.youtubeID != nil {
                            Image(systemName: "play.rectangle.fill").foregroundStyle(.red)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(song.name).lineLimit(1)
                            if let by = song.by {
                                Text("Requested by \(by)").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button { party.removeFromQueue(song) } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack {
                    Button(action: onAdd) {
                        Label("Add songs", systemImage: "plus.circle.fill")
                    }
                    Spacer()
                    Button { ytSheet = true } label: {
                        Label("Add YouTube", systemImage: "play.rectangle.fill")
                    }
                }
                .font(.subheadline.weight(.semibold))
            }
        }
        .sheet(isPresented: $ytSheet) {
            YouTubeLinkSheet(title: "Add from YouTube") { party.addYouTube($0) }
        }
    }
}

// MARK: - Party mode (light show)

struct PartyModeCard: View {
    @EnvironmentObject var party: PartySession

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("Light show").font(.headline)
                Text("Every screen glows the same color in time with the music. Lay the phones around the room and turn the lights off.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Picker("Colors", selection: Binding(
                    get: { party.lightTheme },
                    set: { party.setTheme($0, wave: party.waveOn) })
                ) {
                    ForEach(PartySession.themeNames.indices, id: \.self) { i in
                        Text(PartySession.themeNames[i]).tag(i)
                    }
                }
                .pickerStyle(.segmented)
                Toggle(isOn: Binding(
                    get: { party.waveOn },
                    set: { party.setTheme(party.lightTheme, wave: $0) })
                ) {
                    Text("Wave across phones").font(.subheadline)
                }
                Button { party.setLightShow(true) } label: {
                    Label("Start light show on all phones", systemImage: "sparkles")
                        .bigButton(filled: true)
                }
            }
        }
    }
}

struct LightShowView: View {
    @EnvironmentObject var party: PartySession
    @State private var level: Double = 0
    @State private var average: Double = 0
    @State private var flash: Double = 0
    @State private var hue: Double = 0
    private let tick = Timer.publish(every: 1.0 / 30.0, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            themeColor(theme: party.lightTheme, t: hue, level: level)
                .ignoresSafeArea()
            Color.white.opacity(flash * 0.7).ignoresSafeArea()

            VStack {
                HStack {
                    Spacer()
                    Button {
                        if party.role == .host { party.setLightShow(false) } else { party.exitLightShowLocally() }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.headline)
                            .padding(12)
                            .background(.black.opacity(0.3), in: Circle())
                    }
                    .foregroundStyle(.white)
                }
                Spacer()
                if let t = party.track {
                    Text(t.name)
                        .font(.title2.weight(.heavy))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.85))
                        .shadow(radius: 8)
                }
                if party.role == .host {
                    Button { party.togglePlay() } label: {
                        Image(systemName: party.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title)
                            .frame(width: 64, height: 64)
                            .background(.black.opacity(0.3), in: Circle())
                    }
                    .foregroundStyle(.white)
                    .padding(.top, 8)
                }
                EmojiBar().padding(.top, 12)
            }
            .padding(24)

            VStack {
                Spacer()
                SpectrumView(height: 120)
                    .opacity(0.5)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 4)
            }
            .allowsHitTesting(false)
            .ignoresSafeArea()
            ReactionsOverlay()
            BannerOverlay()
            CountdownOverlay()
            GameOverlays()
        }
        .statusBarHidden()
        .onAppear { UIScreen.main.brightness = 1 }
        .onReceive(tick) { _ in step() }
    }

    private func step() {
        let l = party.level()
        // Same position on every phone, so every screen shows the same color.
        // Wave: each phone runs a little behind the one before it.
        let seatShift = party.waveOn ? Double(party.seatIndex) / Double(max(party.seatTotal, 1)) * 0.5 : 0
        hue = (party.livePosition() / 8 + 1 - seatShift).truncatingRemainder(dividingBy: 1)
        if l > 0.55, l > average * 1.12, l > level {
            flash = 1
            party.beat()
        }
        average = average * 0.92 + l * 0.08
        level = l
        flash = max(0, flash - 0.12)
    }
}

// MARK: - Stereo split

struct SpeakersCard: View {
    @EnvironmentObject var party: PartySession

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Text("Stereo split").font(.headline)
                Text("Put a Left phone on one side of the room and a Right phone on the other for real stereo.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                SideRow(name: "\(party.displayName) (you)",
                        pan: Binding(get: { party.myPan }, set: { party.setMyPan($0) }))
                ForEach(party.peers) { p in
                    SideRow(name: p.name,
                            pan: Binding(get: { p.pan }, set: { party.setPan($0, for: p.peer) }))
                }
                if !party.peers.isEmpty {
                    HStack {
                        Button("Auto stereo") { party.autoStereo() }
                        Spacer()
                        Button("All phones both") { party.allBothChannels() }
                    }
                    .font(.subheadline.weight(.semibold))
                }
            }
        }
    }
}

struct SideRow: View {
    let name: String
    @Binding var pan: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.subheadline).lineLimit(1)
            Picker(name, selection: $pan) {
                Text("Left").tag(-1.0)
                Text("Both").tag(0.0)
                Text("Right").tag(1.0)
            }
            .pickerStyle(.segmented)
        }
    }
}

// MARK: - Reactions

struct EmojiBar: View {
    @EnvironmentObject var party: PartySession
    private let emojis = ["🔥", "🙌", "😂", "❤️", "🕺", "💯"]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(emojis, id: \.self) { e in
                Button { party.sendReaction(e) } label: {
                    Text(e)
                        .font(.title2)
                        .frame(width: 44, height: 44)
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct ReactionsOverlay: View {
    @EnvironmentObject var party: PartySession

    var body: some View {
        if !party.reactions.isEmpty {
            reactionsLayer
        }
    }

    private var reactionsLayer: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            GeometryReader { geo in
                ForEach(party.reactions) { r in
                    let age = min(max(ctx.date.timeIntervalSince(r.born), 0), 3)
                    VStack(spacing: 2) {
                        Text(r.emoji).font(.system(size: 48))
                        Text(r.from)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.black.opacity(0.35), in: Capsule())
                    }
                    .scaleEffect(age < 0.2 ? 0.5 + age * 2.5 : 1)
                    .opacity(1 - age / 3)
                    .position(x: geo.size.width * r.x,
                              y: geo.size.height * (0.85 - age / 3 * 0.6))
                }
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}

// MARK: - Light themes

/// `t` is 0...1 around the color cycle; `level` is loudness 0...1.
func themeColor(theme: Int, t: Double, level: Double) -> Color {
    let b = 0.25 + 0.75 * level
    func band(_ lo: Double, _ hi: Double) -> Double {
        // Smoothly sweep lo → hi → lo.
        let x = 0.5 - 0.5 * cos(t * 2 * .pi)
        return lo + (hi - lo) * x
    }
    switch theme {
    case 1: // Neon: hard cuts between pink, cyan, lime
        let hues = [0.88, 0.52, 0.25]
        return Color(hue: hues[Int(t * 3) % 3], saturation: 1, brightness: b)
    case 2: return Color(hue: band(0.0, 0.11), saturation: 0.95, brightness: b)   // Fire
    case 3: return Color(hue: band(0.48, 0.66), saturation: 0.85, brightness: b)  // Ocean
    case 4: return Color(hue: band(0.22, 0.42), saturation: 0.8, brightness: b)   // Forest
    default: return Color(hue: t, saturation: 0.85, brightness: b)               // Rainbow
    }
}

// MARK: - Host: everyone controls

struct EveryoneCard: View {
    @EnvironmentObject var party: PartySession
    @State private var message = ""
    @State private var master: Double = 1

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Text("Everyone").font(.headline)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Sound").font(.subheadline)
                        Spacer()
                        if party.isYouTube {
                            Text("Not for YouTube").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Picker("Sound", selection: Binding(
                        get: { party.soundPreset },
                        set: { party.setSound($0) })
                    ) {
                        ForEach(SoundPreset.allCases, id: \.self) { p in Text(p.name).tag(p) }
                    }
                    .pickerStyle(.segmented)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("All phones volume").font(.subheadline)
                        Spacer()
                        Text("\(Int(master * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    Slider(value: $master, in: 0...1, onEditingChanged: { editing in
                        if !editing { party.setMasterVolume(master, broadcastNow: true) }
                    })
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Flash a message on every screen").font(.subheadline)
                    HStack {
                        TextField("HAPPY BIRTHDAY", text: $message)
                            .textFieldStyle(.plain)
                            .padding(10)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 10))
                            .submitLabel(.send)
                            .onSubmit(send)
                        Button(action: send) {
                            Image(systemName: "paperplane.fill")
                                .padding(10)
                                .background(Theme.accent, in: Circle())
                                .foregroundStyle(.white)
                        }
                        .disabled(message.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                if !party.peers.isEmpty {
                    Text("Skip votes: \(party.skipVotes) of \(party.skipNeeded) needed")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .onAppear { master = party.masterVolume }
    }

    private func send() {
        party.sendBanner(message)
        message = ""
    }
}

// MARK: - Guest actions

struct GuestActionsCard: View {
    @EnvironmentObject var party: PartySession
    @State private var picking = false
    @State private var ytSheet = false

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Button { picking = true } label: {
                    Label("Request a song", systemImage: "music.note.list")
                        .bigButton(filled: false)
                }
                Button { ytSheet = true } label: {
                    Label("Request a YouTube video", systemImage: "play.rectangle.fill")
                        .bigButton(filled: false)
                }
                if let s = party.requestStatus {
                    Text(s).font(.caption).foregroundStyle(.secondary)
                }
                if party.trackReady {
                    Button { party.voteSkip() } label: {
                        HStack {
                            Image(systemName: party.iVotedSkip ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                            Text(party.iVotedSkip ? "You voted to skip" : "Vote to skip")
                            Spacer()
                            Text("\(party.skipVotes)/\(party.skipNeeded)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                    .disabled(party.iVotedSkip)
                }
                Text("Shake your phone to throw a reaction.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $picking) {
            SongPicker { urls in party.requestSongs(urls) }
                .ignoresSafeArea()
        }
        .sheet(isPresented: $ytSheet) {
            YouTubeLinkSheet(title: "Request from YouTube") { party.requestYouTube($0) }
        }
    }
}

// MARK: - Overlays

struct BannerOverlay: View {
    @EnvironmentObject var party: PartySession

    var body: some View {
        if let b = party.banner {
            VStack(spacing: 6) {
                Text(b.text)
                    .font(.system(size: 54, weight: .black, design: .rounded))
                    .minimumScaleFactor(0.3)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                    .shadow(color: Theme.pink, radius: 18)
                if !b.from.isEmpty {
                    Text(b.from).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.black.opacity(0.55))
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .transition(.opacity)
            .id(b.id)
        }
    }
}

struct CountdownOverlay: View {
    @EnvironmentObject var party: PartySession

    var body: some View {
        if party.countdownAt != nil {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
                let left = party.countdownRemaining() ?? -10
                if left > -1.2 {
                    let n = Int(ceil(left))
                    Text(n > 0 ? "\(min(n, 3))" : "DROP!")
                        .font(.system(size: n > 0 ? 160 : 96, weight: .black, design: .rounded))
                        .foregroundStyle(Theme.accent)
                        .shadow(color: Theme.pink.opacity(0.8), radius: 24)
                        .scaleEffect(1 + 0.25 * (1 - (left - floor(left))))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.black.opacity(0.6))
                        .ignoresSafeArea()
                }
            }
            .allowsHitTesting(false)
        }
    }
}

// MARK: - Shake detection

extension Notification.Name {
    static let deviceDidShake = Notification.Name("deviceDidShake")
}

extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake {
            NotificationCenter.default.post(name: .deviceDidShake, object: nil)
        }
        super.motionEnded(motion, with: event)
    }
}

// MARK: - Join from a browser

struct WebJoinCard: View {
    @EnvironmentObject var party: PartySession
    @State private var qr: UIImage?
    @State private var qrFor: String?

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Join without the app").font(.headline)
                    Spacer()
                    Button { party.refreshWebURL() } label: { Image(systemName: "arrow.clockwise") }
                }
                if let url = party.webURL {
                    Text("Anyone on the same Wi-Fi, or connected to this phone's Personal Hotspot, can scan this with their camera.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if let img = qr {
                        Image(uiImage: img)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 220)
                            .padding(12)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 16))
                            .frame(maxWidth: .infinity)
                    }
                    Text(url)
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity)
                    Text("They tap Join in the page, then the music plays on their phone too, with the light show and reactions. Works on Android and laptops as well.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Connect this phone to Wi-Fi or turn on Personal Hotspot, then tap refresh to get a join code.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .onAppear { party.refreshWebURL(); makeQR() }
        .onChange(of: party.webURL) { _ in makeQR() }
    }

    private func makeQR() {
        guard let url = party.webURL, url != qrFor else { return }
        qrFor = url
        qr = qrImage(url)
    }
}
