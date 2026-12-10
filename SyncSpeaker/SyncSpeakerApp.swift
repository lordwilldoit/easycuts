import SwiftUI

@main
struct SyncSpeakerApp: App {
    @StateObject private var party = PartySession()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(party)
                .onReceive(IntentRouter.shared.$pending) { action in
                    guard let action else { return }
                    IntentRouter.shared.pending = nil
                    switch action {
                    case .host: if party.role != .host { party.startHosting() }
                    case .join: if party.role != .guest { party.startJoining() }
                    case .lightShow: if party.role == .host { party.setLightShow(true) }
                    }
                }
                .preferredColorScheme(.dark)
                .tint(Theme.pink)
        }
    }
}

enum Theme {
    static let pink = Color(red: 1.0, green: 0.47, blue: 0.67)
    static let violet = Color(red: 0.45, green: 0.30, blue: 0.95)
    static let card = Color.white.opacity(0.07)
    static let background = LinearGradient(
        colors: [Color(red: 0.08, green: 0.06, blue: 0.20), Color(red: 0.20, green: 0.05, blue: 0.18)],
        startPoint: .top, endPoint: .bottom)
    static let accent = LinearGradient(colors: [violet, pink], startPoint: .leading, endPoint: .trailing)
}

func formatTime(_ t: Double) -> String {
    guard t.isFinite, t > 0 else { return "0:00" }
    let s = Int(t.rounded(.down))
    return String(format: "%d:%02d", s / 60, s % 60)
}
