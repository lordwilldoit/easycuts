import AppIntents
import Foundation

/// What Siri or a shortcut asked the app to do; the app acts on it when it opens.
final class IntentRouter: ObservableObject {
    static let shared = IntentRouter()
    enum Action { case host, join, lightShow }
    @Published var pending: Action?
}

struct HostPartyIntent: AppIntent {
    static var title: LocalizedStringResource = "Host a SyncSpeaker party"
    static var description = IntentDescription("Opens SyncSpeaker and starts hosting a party.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentRouter.shared.pending = .host
        return .result()
    }
}

struct JoinPartyIntent: AppIntent {
    static var title: LocalizedStringResource = "Join a SyncSpeaker party"
    static var description = IntentDescription("Opens SyncSpeaker and looks for a nearby party.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentRouter.shared.pending = .join
        return .result()
    }
}

struct LightShowIntent: AppIntent {
    static var title: LocalizedStringResource = "Start the SyncSpeaker light show"
    static var description = IntentDescription("Turns on the light show on every phone (when you're hosting).")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentRouter.shared.pending = .lightShow
        return .result()
    }
}

struct SyncSpeakerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: HostPartyIntent(),
                    phrases: ["Start a party with \(.applicationName)", "Host a \(.applicationName) party"],
                    shortTitle: "Host a party", systemImageName: "music.note.house.fill")
        AppShortcut(intent: JoinPartyIntent(),
                    phrases: ["Join a \(.applicationName) party", "Join the party with \(.applicationName)"],
                    shortTitle: "Join a party", systemImageName: "antenna.radiowaves.left.and.right")
        AppShortcut(intent: LightShowIntent(),
                    phrases: ["Start the \(.applicationName) light show"],
                    shortTitle: "Light show", systemImageName: "sparkles")
    }
}
