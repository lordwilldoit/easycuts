import SwiftUI

// MARK: - Host: soundboard, shout-outs, games

struct FunCard: View {
    @EnvironmentObject var party: PartySession
    private let cols = [GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Text("Soundboard").font(.headline)
                LazyVGrid(columns: cols, spacing: 10) {
                    ForEach(SoundFX.board, id: \.self) { fx in
                        Button { party.playSFX(fx) } label: {
                            VStack(spacing: 4) {
                                Text(fx.emoji).font(.title)
                                Text(fx.name).font(.caption.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Button {
                    if party.recordingShout { party.finishShoutRecording() } else { party.recordShout() }
                } label: {
                    Label(party.recordingShout ? "Recording… \(party.shoutSecondsLeft)s (tap to send now)" : "Record a shout-out",
                          systemImage: party.recordingShout ? "stop.circle.fill" : "mic.fill")
                        .bigButton(filled: party.recordingShout)
                }
                Text("Up to 5 seconds. It plays on every phone and the music dips under it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Divider().overlay(Color.white.opacity(0.1))

                Text("Games").font(.headline)
                GameButton(title: party.freezeGameOn ? "Stop freeze dance" : "Freeze dance",
                           detail: "Music stops at random. Everyone freezes!",
                           icon: "snowflake", active: party.freezeGameOn) {
                    party.freezeGameOn ? party.stopFreezeDance() : party.startFreezeDance()
                }
                GameButton(title: party.potatoOn ? "Stop hot potato" : "Hot potato",
                           detail: "A bomb jumps between phones. Holding it when it blows? You're out.",
                           icon: "flame.fill", active: party.potatoOn) {
                    party.potatoOn ? party.stopHotPotato() : party.startHotPotato()
                }
                GameButton(title: "Spotlight", detail: "Picks a random person.",
                           icon: "light.beacon.max.fill", active: false) { party.spotlight() }
                GameButton(title: "Guess the song", detail: "Plays a random bit of the current song. First right answer scores.",
                           icon: "questionmark.circle.fill", active: party.guessRound != nil) { party.startGuessRound() }
                if !party.scores.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Scores").font(.subheadline.weight(.semibold))
                        ForEach(party.scores.sorted { $0.value > $1.value }.prefix(6), id: \.key) { s in
                            HStack {
                                Text(s.key).lineLimit(1)
                                Spacer()
                                Text("\(s.value)").font(.body.monospacedDigit().weight(.bold))
                            }
                            .font(.subheadline)
                        }
                    }
                }
            }
        }
        .disabled(party.track == nil)
        .opacity(party.track == nil ? 0.5 : 1)
    }
}

struct GameButton: View {
    let title: String
    let detail: String
    let icon: String
    let active: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.title3)
                    .frame(width: 36, height: 36)
                    .background(active ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.card), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).fontWeight(.semibold)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Host: crossfade, timer, auto-sync, history

struct ExtrasCard: View {
    @EnvironmentObject var party: PartySession

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Toggle(isOn: Binding(get: { party.transitionsOn }, set: { party.setTransitions($0) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Fade between songs").font(.subheadline)
                        Text("Each song fades out and the next fades in.").font(.caption).foregroundStyle(.secondary)
                    }
                }

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Party timer").font(.subheadline)
                        if let end = party.partyEndsAt {
                            TimelineView(.periodic(from: .now, by: 1)) { _ in
                                Text("Music fades out in \(formatTime(max(0, end - clockNow())))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            Text("Off").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Menu {
                        Button("Off") { party.setPartyTimer(minutes: nil) }
                        ForEach([15, 30, 45, 60, 90, 120], id: \.self) { m in
                            Button("\(m) minutes") { party.setPartyTimer(minutes: m) }
                        }
                    } label: {
                        Label("Set", systemImage: "moon.zzz.fill").font(.subheadline.weight(.semibold))
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Button { party.startAutoSync() } label: {
                        Label(party.calibrating ? "Auto-syncing…" : "Auto-sync with the mic", systemImage: "waveform.badge.mic")
                            .font(.subheadline.weight(.semibold))
                    }
                    .disabled(party.peers.isEmpty || party.calibrating)
                    Text(party.calibrationMessage ?? "Each phone listens for clicks and fixes its own timing. Put phones near each other, room quiet. Browser guests use their slider instead.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(party.calibrationResults.sorted { $0.key < $1.key }, id: \.key) { r in
                        Text("\(r.key): \(r.value >= 0 ? "+" : "")\(r.value) ms")
                            .font(.caption.monospacedDigit())
                    }
                }

                if !party.history.isEmpty {
                    Divider().overlay(Color.white.opacity(0.1))
                    Text("Played tonight").font(.headline)
                    ForEach(party.history.prefix(12)) { item in
                        HStack(spacing: 10) {
                            Image(systemName: item.youtubeID != nil ? "play.rectangle.fill" : "music.note")
                                .foregroundStyle(item.youtubeID != nil ? Color.red : Theme.pink)
                            Text(item.name).lineLimit(1).font(.subheadline)
                            Spacer()
                            Button { party.requeue(item) } label: {
                                Image(systemName: "text.badge.plus")
                            }
                            .disabled(item.url == nil && item.youtubeID == nil)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Visualizer

struct SpectrumView: View {
    @EnvironmentObject var party: PartySession
    var height: CGFloat = 70

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !party.isPlaying)) { _ in
            let bars = party.spectrum()
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(bars.indices, id: \.self) { i in
                    Capsule()
                        .fill(Theme.accent)
                        .frame(height: max(4, height * bars[i]))
                }
            }
            .frame(height: height, alignment: .bottom)
        }
    }
}

// MARK: - Overlays on every phone

struct GameOverlays: View {
    @EnvironmentObject var party: PartySession

    var body: some View {
        ZStack {
            if party.frozen {
                BigOverlay(emoji: "🧊", title: "FREEZE!", subtitle: "Don't move…", color: .cyan)
            }
            if let holder = party.potatoHolder {
                if party.potatoBoom {
                    BigOverlay(emoji: "💥", title: holder == party.myName ? "BOOM! You're out" : "BOOM!",
                               subtitle: holder == party.myName ? "" : "\(holder) is out", color: .orange)
                } else if holder == party.myName {
                    PotatoHeldOverlay()
                } else {
                    VStack {
                        Spacer()
                        Text("💣 \(holder) has the bomb")
                            .font(.headline)
                            .padding(.horizontal, 18).padding(.vertical, 12)
                            .background(.black.opacity(0.6), in: Capsule())
                            .padding(.bottom, 40)
                    }
                    .allowsHitTesting(false)
                }
            }
            if let name = party.spotlightName {
                if name == party.myName {
                    ZStack {
                        Color.white.ignoresSafeArea()
                        VStack(spacing: 8) {
                            Text("🔦").font(.system(size: 80))
                            Text("YOU!").font(.system(size: 72, weight: .black, design: .rounded)).foregroundStyle(.black)
                        }
                    }
                    .allowsHitTesting(false)
                } else {
                    BigOverlay(emoji: "🔦", title: name, subtitle: "is in the spotlight", color: .yellow)
                }
            }
            if let r = party.guessRound { GuessOverlay(round: r) }
            if let res = party.guessResult {
                BigOverlay(emoji: res.winner.isEmpty ? "🤷" : "🏆",
                           title: res.winner.isEmpty ? "Nobody got it" : "\(res.winner) got it!",
                           subtitle: "It was “\(res.answer)”", color: Theme.pink)
            }
        }
    }
}

struct BigOverlay: View {
    let emoji: String
    let title: String
    let subtitle: String
    let color: Color

    var body: some View {
        VStack(spacing: 10) {
            Text(emoji).font(.system(size: 90))
            Text(title)
                .font(.system(size: 52, weight: .black, design: .rounded))
                .minimumScaleFactor(0.4)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
                .shadow(color: color, radius: 20)
            if !subtitle.isEmpty {
                Text(subtitle).font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.7))
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

struct PotatoHeldOverlay: View {
    @State private var pulse = false
    var body: some View {
        ZStack {
            Color.red.opacity(pulse ? 0.85 : 0.55).ignoresSafeArea()
            VStack(spacing: 8) {
                Text("💣").font(.system(size: 110)).scaleEffect(pulse ? 1.15 : 0.95)
                Text("You have the bomb!").font(.title.weight(.black))
                Text("Pass it on…").font(.headline).opacity(0.8)
            }
            .foregroundStyle(.white)
        }
        .allowsHitTesting(false)
        .onAppear { withAnimation(.easeInOut(duration: 0.3).repeatForever(autoreverses: true)) { pulse = true } }
    }
}

struct GuessOverlay: View {
    @EnvironmentObject var party: PartySession
    let round: GuessRound

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
            let now = party.hostClockNow()
            let left = max(0, round.ends - now)
            VStack(spacing: 16) {
                Text("🎵 Guess the song").font(.title.weight(.black))
                Text(now < round.at ? "Get ready…" : "\(Int(ceil(left)))s left")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(.secondary)
                ForEach(round.choices, id: \.self) { c in
                    Button { party.answerGuess(c) } label: {
                        Text(c)
                            .font(.headline)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity)
                            .padding(16)
                            .background {
                                if round.myChoice == c {
                                    RoundedRectangle(cornerRadius: 14).fill(Theme.accent)
                                } else {
                                    RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.12))
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .disabled(round.myChoice != nil)
                }
                if round.myChoice != nil {
                    Text("Locked in. Waiting for the others…").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(.white)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.black.opacity(0.85))
            .ignoresSafeArea()
        }
    }
}

/// Small note on guests while auto-sync runs or after it finishes.
struct CalibrationToast: View {
    @EnvironmentObject var party: PartySession
    var body: some View {
        if party.role == .guest, let msg = party.calibrationMessage {
            VStack {
                HStack(spacing: 8) {
                    if party.calibrating { ProgressView().tint(.white) }
                    Text(msg).font(.subheadline.weight(.semibold))
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.black.opacity(0.7), in: Capsule())
                .padding(.top, 8)
                Spacer()
            }
            .allowsHitTesting(false)
            .onAppear {
                if !party.calibrating {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 6) { party.calibrationMessage = nil }
                }
            }
        }
    }
}
