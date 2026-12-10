import AVFoundation
import GrimoireCore
import Observation
import SharedUI
import SwiftUI

/// Plays one recording. Only one plays at a time: starting another pauses this one.
@MainActor @Observable
final class VoicePlayback: NSObject, AVAudioPlayerDelegate {
    private(set) var isPlaying = false
    private(set) var position: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var url: URL?
    @ObservationIgnored private weak static var current: VoicePlayback?

    var progress: Double { duration > 0 ? position / duration : 0 }

    /// Prepares the file if it's on this device; false when it isn't (yet: sync brings it).
    @discardableResult
    func load(_ url: URL) -> Bool {
        guard url != self.url || player == nil else { return true }
        stop()
        self.url = url
        guard FileManager.default.fileExists(atPath: url.path), let p = try? AVAudioPlayer(contentsOf: url) else { player = nil; return false }
        p.delegate = self
        p.prepareToPlay()
        player = p
        duration = p.duration
        position = 0
        return true
    }

    var isLoaded: Bool { player != nil }

    func toggle() { if isPlaying { pause() } else { play() } }

    func play() {
        guard let player else { return }
        #if os(iOS)
        guard !VoiceRecorder.shared.isRecording else { return }   // switching the session to playback would cut the recording
        #endif
        if let other = Self.current, other !== self { other.pause() }
        Self.current = self
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        if player.currentTime >= player.duration - 0.05 { player.currentTime = 0 }
        player.play()
        isPlaying = true
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self.map { $0.position = $0.player?.currentTime ?? 0 } }
        }
    }

    func pause() {
        let wasPlaying = isPlaying
        player?.pause()
        isPlaying = false
        #if os(iOS)
        // Give the audio back (music he was playing resumes), unless a recording owns the session now.
        if wasPlaying, !VoiceRecorder.shared.isRecording {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        #endif
        timer?.invalidate(); timer = nil
        position = player?.currentTime ?? position
    }

    func stop() { pause(); player?.currentTime = 0; position = 0 }

    func seek(to fraction: Double) {
        guard let player else { return }
        player.currentTime = max(0, min(1, fraction)) * player.duration
        position = player.currentTime
    }

    nonisolated func audioPlayerDidFinishPlaying(_: AVAudioPlayer, successfully _: Bool) {
        Task { @MainActor in self.pause(); self.position = self.duration }
    }
}

/// The player drawn under a voice-note block: play/pause, a scrubber and the time. When the transcript failed it offers to
/// try again; when the recording hasn't reached this device yet it says so.
struct VoiceNotePlayer: View {
    let store: GraphStore
    let blockID: String?
    let info: VoiceNote.Info
    @State private var playback = VoicePlayback()
    @State private var available = false

    /// The room the editor leaves under the block for the player: its height plus the gap above it.
    static let height: CGFloat = 40

    private var isRecording: Bool {
        #if os(iOS)
        VoiceRecorder.shared.isRecording
        #else
        false
        #endif
    }
    static var reserved: CGFloat { height + Space.s }

    var body: some View {
        HStack(spacing: Space.s) {
            Button { playback.toggle() } label: {
                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                    .appText(.note, weight: .semibold)
                    .foregroundStyle(available ? ThemeColor.accent : ThemeColor.faint)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(ThemeColor.field))
                    .contentShape(Circle())
            }
            .buttonStyle(.pressable)
            .disabled(!available || isRecording)
            .accessibilityLabel(playback.isPlaying ? "Pause voice note" : "Play voice note")

            if available {
                Scrubber(value: playback.progress, accessibilityLabel: "Voice note position",
                         valueText: { VoiceNote.formatDuration($0 * playback.duration) }) { playback.seek(to: $0) }
                Text("\(VoiceNote.formatDuration(playback.position)) / \(VoiceNote.formatDuration(playback.duration))")
                    .appText(.note).monospacedDigit().foregroundStyle(ThemeColor.dim).fixedSize()
            } else {
                Text("The recording hasn't synced to this device yet").appText(.note).foregroundStyle(ThemeColor.dim).lineLimit(1)
                Spacer(minLength: 0)
            }
            if info.state == .failed, let blockID {
                Button("Retry transcript") { store.retryTranscript(blockID: blockID) }
                    .buttonStyle(.secondary).controlSize(.small).fixedSize()
            }
        }
        .padding(.horizontal, Space.s)
        .frame(height: Self.height)
        .frame(maxWidth: 520, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.card).fill(ThemeColor.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(ThemeColor.line))
        .onAppear { available = playback.load(store.graph.assetFile(info.assetPath)) }
        .onChange(of: info.assetPath) { _, path in available = playback.load(store.graph.assetFile(path)) }
        // A recording that arrives by sync becomes playable without reopening the page.
        .onChange(of: store.revision) { _, _ in if !available { available = playback.load(store.graph.assetFile(info.assetPath)) } }
        .onDisappear { playback.pause() }
    }
}

/// The players over the editor, each in the room its voice-note block left under its text.
struct VoiceNoteLayer: View {
    let store: GraphStore
    let slots: [VoiceNoteSlot]

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(slots, id: \.key) { slot in
                VoiceNotePlayer(store: store, blockID: slot.blockID, info: slot.info)
                    .frame(width: min(slot.rect.width, 520), height: slot.rect.height, alignment: .leading)
                    .offset(x: slot.rect.minX, y: slot.rect.minY)
            }
        }
    }
}
