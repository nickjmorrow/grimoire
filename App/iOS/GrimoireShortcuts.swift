import AppIntents

struct GrimoireShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: VoiceJournalIntent(),
                    phrases: ["Voice journal in \(.applicationName)", "Record a voice note in \(.applicationName)"],
                    shortTitle: "Voice journal", systemImageName: "mic")
    }
}
