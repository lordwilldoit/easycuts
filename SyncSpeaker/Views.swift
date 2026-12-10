import SwiftUI
import UIKit
import UniformTypeIdentifiers
import MultipeerConnectivity

struct RootView: View {
    @EnvironmentObject var party: PartySession

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            switch party.role {
            case .none: HomeView()
            case .host: HostView()
            case .guest: GuestView()
            }
            ReactionsOverlay()
            BannerOverlay()
            CountdownOverlay()
            GameOverlays()
            CalibrationToast()
        }
        .onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { _ in
            // Shake the phone to throw a random reaction.
            if party.role != .none, party.track != nil {
                party.sendReaction(["🔥", "🙌", "🎉", "🕺", "💥", "🤘"].randomElement()!)
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { party.lightShowOn },
            set: { on in
                if !on {
                    if party.role == .host { party.setLightShow(false) } else { party.exitLightShowLocally() }
                }
            })
        ) {
            LightShowView().environmentObject(party)
        }
        .alert("Heads up", isPresented: Binding(
            get: { party.errorMessage != nil },
            set: { if !$0 { party.errorMessage = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(party.errorMessage ?? "")
        }
    }
}

// MARK: - Home

struct HomeView: View {
    @EnvironmentObject var party: PartySession

    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            SpeakerPulse(active: true, size: 150)
            VStack(spacing: 8) {
                Text("SyncSpeaker")
                    .font(.system(size: 38, weight: .heavy, design: .rounded))
                Text("Turn every iPhone in the room into one big speaker.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("This phone's name").font(.caption).foregroundStyle(.secondary)
                TextField("Name", text: $party.displayName)
                    .textFieldStyle(.plain)
                    .padding(12)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
            }
            .padding(.horizontal, 8)
            Spacer()
            VStack(spacing: 12) {
                Button { party.startHosting() } label: {
                    Label("Host a party", systemImage: "music.note.house.fill")
                        .bigButton(filled: true)
                }
                Button { party.startJoining() } label: {
                    Label("Join a party", systemImage: "antenna.radiowaves.left.and.right")
                        .bigButton(filled: false)
                }
            }
            Text("Keep all phones on the same Wi-Fi or with Wi-Fi and Bluetooth turned on.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
    }
}

// MARK: - Host

struct HostView: View {
    @EnvironmentObject var party: PartySession
    @State private var picking = false

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                TopBar(title: "Hosting", subtitle: "\(party.peers.count + 1) phone\(party.peers.isEmpty ? "" : "s") in the party")

                NowPlayingCard(controls: true) { picking = true }

                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Phones").font(.headline)
                        PeerLine(name: "\(party.displayName) (you)", detail: "Host", ok: true)
                        if party.peers.isEmpty && party.webGuests.isEmpty {
                            Text("Waiting for phones to join… Open SyncSpeaker and tap Join a party, or scan the QR code below from any browser.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(party.peers) { p in
                            PeerLine(name: p.name, detail: detail(for: p), ok: isReady(p))
                        }
                        ForEach(party.webGuests.indices, id: \.self) { i in
                            PeerLine(name: party.webGuests[i], detail: "Browser", ok: true)
                        }
                        if party.isPlaying && !party.peers.isEmpty {
                            Button { party.resyncEveryone() } label: {
                                Label("Re-sync all phones", systemImage: "arrow.triangle.2.circlepath")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .padding(.top, 4)
                        }
                    }
                }

                WebJoinCard()

                if party.track != nil { QueueCard { picking = true } }

                PartyModeCard()

                SpeakersCard()

                FunCard()

                EveryoneCard()

                ExtrasCard()

                ThisPhoneCard()
            }
            .padding(20)
        }
        .sheet(isPresented: $picking) {
            SongPicker { urls in party.importSongs(from: urls) }
                .ignoresSafeArea()
        }
    }

    private func isReady(_ p: PeerRow) -> Bool {
        guard let t = party.track else { return true }
        return p.readyTrackID == t.id
    }

    private func detail(for p: PeerRow) -> String {
        if party.track == nil { return "Connected" }
        if isReady(p) { return p.rttMs.map { "Ready · \($0) ms link" } ?? "Ready" }
        if let prog = p.sendProgress { return "Getting song \(Int(prog.fractionCompleted * 100))%" }
        return "Getting song…"
    }
}

// MARK: - Guest

struct GuestView: View {
    @EnvironmentObject var party: PartySession

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if let host = party.connectedHost {
                    TopBar(title: "Joined", subtitle: "Connected to \(host.displayName)")
                    NowPlayingCard(controls: false, onPick: {})
                    GuestActionsCard()
                    ThisPhoneCard()
                } else {
                    TopBar(title: "Join a party", subtitle: "Looking for nearby hosts…")
                    Card {
                        VStack(alignment: .leading, spacing: 12) {
                            if party.foundHosts.isEmpty {
                                HStack(spacing: 12) {
                                    ProgressView()
                                    Text("Searching… make sure the host tapped Host a party.")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            ForEach(party.foundHosts, id: \.self) { host in
                                Button { party.join(host) } label: {
                                    HStack {
                                        Image(systemName: "music.note.house.fill")
                                            .foregroundStyle(Theme.pink)
                                        Text(host.displayName).fontWeight(.semibold)
                                        Spacer()
                                        if party.connectingTo == host {
                                            ProgressView()
                                        } else {
                                            Text("Join").foregroundStyle(Theme.pink)
                                        }
                                    }
                                    .padding(.vertical, 6)
                                }
                                .buttonStyle(.plain)
                                .disabled(party.connectingTo != nil)
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
    }
}

// MARK: - Shared pieces

struct NowPlayingCard: View {
    @EnvironmentObject var party: PartySession
    let controls: Bool
    let onPick: () -> Void
    @State private var ytSheet = false

    init(controls: Bool, onPick: @escaping () -> Void) {
        self.controls = controls
        self.onPick = onPick
    }

    var body: some View {
        Card {
            VStack(spacing: 16) {
                if party.isYouTube {
                    YouTubePlayerView(webView: party.youtube.webView)
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .allowsHitTesting(false)
                } else if party.track != nil && party.trackReady {
                    SpectrumView(height: 80)
                        .padding(.top, 8)
                } else {
                    SpeakerPulse(active: party.isPlaying, size: 110)
                        .padding(.top, 4)
                }

                if let t = party.track {
                    VStack(spacing: 4) {
                        Text(t.name)
                            .font(.title3.weight(.bold))
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                        Text(status).font(.footnote).foregroundStyle(.secondary)
                    }

                    if party.isYouTube && !party.trackReady {
                        ProgressView().tint(Theme.pink)
                    } else if let p = party.receiveProgress, !party.trackReady {
                        ProgressView(value: p).tint(Theme.pink)
                    } else {
                        ProgressSlider(controls: controls)
                    }

                    if controls {
                        HStack(spacing: 36) {
                            Button { party.seek(to: party.livePosition() - 10) } label: {
                                Image(systemName: "gobackward.10").font(.title2)
                            }
                            Button { party.togglePlay() } label: {
                                Image(systemName: party.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.title.weight(.bold))
                                    .frame(width: 72, height: 72)
                                    .background(Theme.accent, in: Circle())
                                    .foregroundStyle(.white)
                            }
                            Button { party.skipToNext() } label: {
                                Image(systemName: "forward.end.fill").font(.title2)
                            }
                            .disabled(party.queue.isEmpty)
                        }
                        Button { party.drop() } label: {
                            Label("Countdown drop", systemImage: "timer")
                                .font(.subheadline.weight(.semibold))
                        }
                        .disabled(!party.trackReady)
                    }
                    if party.trackReady { EmojiBar() }
                } else if controls {
                    Text("Pick songs from Files to start the party. Pick several to make a queue.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button(action: onPick) {
                        Label("Choose songs", systemImage: "music.note.list").bigButton(filled: true)
                    }
                    Button { ytSheet = true } label: {
                        Label("Play from YouTube", systemImage: "play.rectangle.fill").bigButton(filled: false)
                    }
                    Text("MP3, M4A, WAV or AIFF. Apple Music and Spotify songs are protected and can't be shared.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                } else {
                    Text("Waiting for the host to pick a song…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $ytSheet) {
            YouTubeLinkSheet(title: "Play from YouTube") { party.addYouTube($0) }
        }
    }

    private var status: String {
        if !party.trackReady {
            if party.isYouTube { return "Loading from YouTube…" }
            if let p = party.receiveProgress { return "Getting the song… \(Int(p * 100))%" }
            return "Getting the song…"
        }
        return party.isPlaying ? "Playing in sync" : "Paused"
    }
}

struct ThisPhoneCard: View {
    @EnvironmentObject var party: PartySession

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("This phone").font(.headline)
                    Spacer()
                    if let ms = party.linkMs {
                        Text("\(ms) ms link")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(ms < 30 ? Color.green : Color.orange)
                    }
                }
                if party.role == .guest && party.soundPreset != .flat {
                    Label("Sound: \(party.soundPreset.name)", systemImage: "slider.vertical.3")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if party.role == .guest {
                    Label("Playing: \(sideName(party.myPan))", systemImage: "hifispeaker")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Toggle(isOn: $party.vibrateOnBeat) {
                    Label("Vibrate on the beat in light show", systemImage: "waveform.path")
                        .font(.subheadline)
                }
                if party.role == .guest && party.masterVolume < 0.999 {
                    Text("Host set everyone's volume to \(Int(party.masterVolume * 100))%")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if party.torchAvailable {
                    Toggle(isOn: $party.strobe) {
                        Label("Flashlight on the beat in light show", systemImage: "flashlight.on.fill")
                            .font(.subheadline)
                    }
                }
                HStack {
                    Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                    Slider(value: $party.volume, in: 0...1)
                    Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Fine-tune timing").font(.subheadline)
                        Spacer()
                        Text(nudgeLabel).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    Slider(value: $party.nudgeMs, in: -250...250, step: 5,
                           onEditingChanged: { editing in if !editing { party.resyncThisPhone() } })
                    HStack {
                        Text("Later").font(.caption2)
                        Spacer()
                        Button("Reset") {
                            party.nudgeMs = 0
                            party.resyncThisPhone()
                        }
                        .font(.caption)
                        Spacer()
                        Text("Earlier").font(.caption2)
                    }
                    .foregroundStyle(.secondary)
                }
                if party.isPlaying {
                    Button { party.resyncThisPhone() } label: {
                        Label("Re-sync this phone", systemImage: "arrow.triangle.2.circlepath")
                            .font(.subheadline.weight(.semibold))
                    }
                }
            }
        }
    }

    private var nudgeLabel: String {
        let v = Int(party.nudgeMs)
        if v == 0 { return "in sync" }
        return v > 0 ? "\(v) ms earlier" : "\(-v) ms later"
    }
}

struct TopBar: View {
    @EnvironmentObject var party: PartySession
    let title: String
    let subtitle: String

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.largeTitle.weight(.heavy))
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Leave") { party.leave() }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Theme.card, in: Capsule())
        }
    }
}

struct PeerLine: View {
    let name: String
    let detail: String
    let ok: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "iphone")
                .font(.title3)
                .foregroundStyle(ok ? Theme.pink : Color.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).fontWeight(.semibold).lineLimit(1)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: ok ? "checkmark.circle.fill" : "arrow.down.circle")
                .foregroundStyle(ok ? Color.green : Color.secondary)
        }
    }
}

struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 22))
    }
}

struct SpeakerPulse: View {
    let active: Bool
    let size: CGFloat
    @State private var pulse = false

    var body: some View {
        ZStack {
            ForEach(0..<3) { i in
                Circle()
                    .stroke(Theme.pink.opacity(0.35 - Double(i) * 0.1), lineWidth: 2)
                    .frame(width: size, height: size)
                    .scaleEffect(active && pulse ? 1.0 + CGFloat(i + 1) * 0.18 : 1.0)
            }
            Circle()
                .fill(Theme.accent)
                .frame(width: size * 0.72, height: size * 0.72)
            Image(systemName: "hifispeaker.2.fill")
                .font(.system(size: size * 0.26, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: size * 1.6, height: size * 1.6)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}

extension View {
    func bigButton(filled: Bool) -> some View {
        self
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .foregroundStyle(.white)
            .background {
                if filled {
                    RoundedRectangle(cornerRadius: 16).fill(Theme.accent)
                } else {
                    RoundedRectangle(cornerRadius: 16).fill(Theme.card)
                }
            }
    }
}

/// Files picker that copies the song into the app. Accepts any file so
/// nothing is greyed out; unplayable files get an error after picking.
struct SongPicker: UIViewControllerRepresentable {
    let onPick: ([URL]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let types: [UTType] = [.audio, .mp3, .mpeg4Audio, .wav, .aiff, .item]
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: ([URL]) -> Void
        init(onPick: @escaping ([URL]) -> Void) { self.onPick = onPick }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard !urls.isEmpty else { return }
            onPick(urls)
        }
    }
}

/// Song progress. Redraws itself twice a second instead of the whole screen.
struct ProgressSlider: View {
    @EnvironmentObject var party: PartySession
    let controls: Bool
    @State private var scrub: Double = 0
    @State private var scrubbing = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: party.isPlaying ? 0.5 : 60)) { _ in
            let pos = party.livePosition()
            VStack(spacing: 2) {
                Slider(value: Binding(get: { scrubbing ? scrub : pos }, set: { scrub = $0 }),
                       in: 0...max(party.duration, 1),
                       onEditingChanged: { editing in
                           if editing { scrub = pos }
                           scrubbing = editing
                           if !editing { party.seek(to: scrub) }
                       })
                    .disabled(!controls)
                HStack {
                    Text(formatTime(scrubbing ? scrub : pos))
                    Spacer()
                    Text(formatTime(party.duration))
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
    }
}
