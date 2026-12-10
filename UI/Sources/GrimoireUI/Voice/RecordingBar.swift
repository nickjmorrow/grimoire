#if os(iOS)
import GrimoireCore
import SharedUI
import SwiftUI

/// Shown under the bar while a voice note records: how long it's been, and Stop.
struct RecordingBar: View {
    let store: GraphStore
    let startedAt: Date

    var body: some View {
        HStack(spacing: Space.s) {
            Circle().fill(ThemeColor.danger).frame(width: 8, height: 8).accessibilityHidden(true)
            TimelineView(.periodic(from: startedAt, by: 1)) { context in
                Text("Recording · \(VoiceNote.formatDuration(context.date.timeIntervalSince(startedAt)))")
                    .appText(.note, weight: .medium).monospacedDigit().foregroundStyle(ThemeColor.text)
            }
            Spacer()
            Button("Stop") { store.toggleRecording() }.buttonStyle(.secondary).controlSize(.small)
        }
        .padding(.horizontal, Space.m).padding(.vertical, Space.xs)
        .background(ThemeColor.card)
        .accessibilityElement(children: .combine)
    }
}
#endif
