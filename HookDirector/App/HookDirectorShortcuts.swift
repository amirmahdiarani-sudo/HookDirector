import AppIntents

struct StartViralShootIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Viral Talking-Head Shoot"
    static var description = IntentDescription("Opens HookDirector camera ready to coach your framing, mic, and viral hook.")
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        return .result()
    }
}

struct HookDirectorShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartViralShootIntent(),
            phrases: [
                "Start a viral shoot in \(.applicationName)",
                "Open AI director camera in \(.applicationName)",
                "Film a Reel with \(.applicationName)"
            ],
            shortTitle: "Start Viral Shoot",
            systemImageName: "video.badge.waveform"
        )
    }
}
