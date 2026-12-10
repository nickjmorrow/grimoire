import ActivityKit
import AppIntents
import GrimoireUI
import SharedUI
import SwiftUI
import WidgetKit

@main
struct GrimoireWidgets: WidgetBundle {
    var body: some Widget {
        VoiceJournalControl()
        VoiceRecordingLiveActivity()
    }
}

/// A Control Center, Lock Screen and Action Button control that starts (or stops) a voice note.
struct VoiceJournalControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.nicholai.grimoire.ios.voice-journal") {
            ControlWidgetButton(action: VoiceJournalIntent()) { Label("Voice journal", systemImage: "mic") }
        }
        .displayName("Voice journal")
        .description("Record a voice note onto today's journal.")
    }
}

/// What shows while a voice note records: on the Lock Screen and in the Dynamic Island.
struct VoiceRecordingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: VoiceRecordingAttributes.self) { context in
            HStack(spacing: 12) {
                Image(systemName: "mic.fill").foregroundStyle(ThemeColor.danger)
                Text("Recording a voice note").font(.headline)
                Spacer()
                elapsed(context.state.startedAt).font(.headline)
                Button(role: .destructive, intent: StopVoiceJournalIntent()) { Image(systemName: "stop.fill") }
            }
            .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName: "mic.fill").foregroundStyle(ThemeColor.danger) }
                DynamicIslandExpandedRegion(.center) { Text("Voice note") }
                DynamicIslandExpandedRegion(.trailing) { elapsed(context.state.startedAt) }
                DynamicIslandExpandedRegion(.bottom) {
                    Button(role: .destructive, intent: StopVoiceJournalIntent()) { Label("Stop", systemImage: "stop.fill") }
                }
            } compactLeading: {
                Image(systemName: "mic.fill").foregroundStyle(ThemeColor.danger)
            } compactTrailing: {
                elapsed(context.state.startedAt).frame(maxWidth: 44)
            } minimal: {
                Image(systemName: "mic.fill").foregroundStyle(ThemeColor.danger)
            }
        }
    }

    private func elapsed(_ start: Date) -> some View {
        Text(timerInterval: start...Date.distantFuture, countsDown: false).monospacedDigit()
    }
}
