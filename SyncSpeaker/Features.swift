import SwiftUI
import Combine
import MultipeerConnectivity

func sideName(_ pan: Double) -> String {
    pan < -0.5 ? "Left speaker" : pan > 0.5 ? "Right speaker" : "Both channels"
}

// MARK: - Queue

struct QueueCard: View {
    @EnvironmentObject var party: PartySession
    let onAdd: () -> Void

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
                        Text(song.name).lineLimit(1)
                        Spacer()
                        Button { party.removeFromQueue(song) } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Button(action: onAdd) {
                    Label("Add songs", systemImage: "plus.circle.fill").font(.subheadline.weight(.semibold))
                }
            }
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
            Color(hue: hue, saturation: 0.85, brightness: 0.25 + 0.75 * level)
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

            ReactionsOverlay()
        }
        .statusBarHidden()
        .onAppear { UIScreen.main.brightness = 1 }
        .onReceive(tick) { _ in step() }
    }

    private func step() {
        let l = party.level()
        // Same position on every phone, so every screen shows the same color.
        hue = (party.livePosition() / 8).truncatingRemainder(dividingBy: 1)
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
        TimelineView(.animation) { ctx in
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
