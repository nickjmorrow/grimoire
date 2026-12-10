import AppIntents
import GrimoireUI

/// "Voice journal": starts recording a voice note onto today's journal without opening Grimoire (Action Button, Shortcuts,
/// the Control Center / Lock Screen control); run again, it stops. iOS requires a Live Activity while it records, which the
/// recorder starts.
struct VoiceJournalIntent: AudioRecordingIntent {
    static let title: LocalizedStringResource = "Voice journal"
    static let description = IntentDescription("Records a voice note onto today's journal in Grimoire. Run it again to stop.")

    @MainActor
    func perform() async throws -> some IntentResult {
        // iOS runs a recording intent in the app (in the background); were it ever run inside the widget extension, a
        // recording there would land where the app can't find it, so it refuses instead.
        guard Bundle.main.bundleURL.pathExtension != "appex" else { throw VoiceJournalError.notInApp }
        try await VoiceRecorder.shared.toggle()
        return .result()
    }
}

enum VoiceJournalError: Error, CustomLocalizedStringResourceConvertible {
    case notInApp
    var localizedStringResource: LocalizedStringResource { "Open Grimoire and tap the microphone to record." }
}

/// The Stop button on the recording's Live Activity.
struct StopVoiceJournalIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop voice note"
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        VoiceRecorder.shared.stop()
        return .result()
    }
}
