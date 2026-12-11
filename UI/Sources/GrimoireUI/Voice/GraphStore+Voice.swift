import AVFoundation
import Foundation
import GrimoireCore
import SharedUI
#if os(iOS)
import UIKit
#endif

/// Voice notes: recordings become new blocks on today's journal, and their transcripts are filled in afterwards. The audio
/// block is written first, so a transcript that fails (or never comes) never costs the recording; a failed one can be retried.
extension GraphStore {
    /// Blocks being transcribed right now, so one isn't started twice.
    @MainActor private static var transcribing: Set<String> = []

    /// Called from `start()`. iPhone: files recordings that finished while the graph was closed and goes on with transcripts
    /// a closed app left pending. Only the device that recorded a note transcribes it on its own; any device can retry.
    func startVoiceNotes() {
        #if os(iOS)
        let recorder = VoiceRecorder.shared
        recorder.onReady = { [weak self] in self?.fileReadyRecordings() }
        recorder.recoverUnfinished()
        #if DEBUG
        // Headless checks: `-voice.sample <file>` files a copy of a recording through the same path a real one takes.
        if let sample = UserDefaults.standard.string(forKey: "voice.sample") {
            let ready = VoiceRecorder.readyFolder.appendingPathComponent(VoiceFiling.fileName(startedAt: Date()))
                .deletingPathExtension().appendingPathExtension(URL(fileURLWithPath: sample).pathExtension)
            try? FileManager.default.createDirectory(at: VoiceRecorder.readyFolder, withIntermediateDirectories: true)
            try? FileManager.default.copyItem(at: URL(fileURLWithPath: sample), to: ready)
        }
        #endif
        fileReadyRecordings()
        let mine = VoiceFiling.recordedHere
        for note in (try? graph.pendingVoiceNotes()) ?? [] where mine.contains(note.blockID) { transcribe(blockID: note.blockID) }
        #endif
    }

    #if os(iOS)
    /// Files every finished recording as a new block at the end of its day's journal and starts its transcript. A recording
    /// that can't be read (cut off by a crash) stays where it is rather than being lost.
    public func fileReadyRecordings() {
        flushAndWait()
        let (filed, unreadable) = VoiceFiling.fileReady(into: graph)
        if unreadable > 0 { show("A recording couldn't be read; it's kept on this iPhone") }
        guard !filed.isEmpty else { return }
        databaseChanged()
        for id in filed { transcribe(blockID: id) }
    }
    #endif

    /// Transcribes a voice note that's waiting for its transcript, on this device, and puts the text in place of the
    /// "Transcribing…" line (or marks it failed).
    public func transcribe(blockID: String) {
        guard !Self.transcribing.contains(blockID), let block = block(id: blockID), let info = VoiceNote.info(in: block.text),
              info.state == .pending else { return }
        let url = graph.assetFile(info.assetPath)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        Self.transcribing.insert(blockID)
        #if os(iOS)
        // Finish even if he locks the phone right after recording.
        let background = BackgroundTime(name: "Transcribe voice note")
        #endif
        let task = Task { @MainActor in
            defer {
                Self.transcribing.remove(blockID)
                #if os(iOS)
                background.end()
                #endif
            }
            do {
                let segments = try await VoiceTranscriber.transcribe(url)
                try Task.checkCancellation()
                flushAndWait()
                try graph.fillTranscript(blockID: blockID, paragraphs: VoiceNote.paragraphs(segments))
            } catch where Task.isCancelled {
                // Out of background time: left pending, and picked up again when Grimoire next opens.
                return
            } catch {
                AppLog.store.failed("transcribing voice note", id: blockID, error)
                flushAndWait()
                _ = try? graph.failTranscript(blockID: blockID)
                show("Couldn't transcribe the voice note: \(error.localizedDescription)")
            }
            databaseChanged()
        }
        #if os(iOS)
        background.onExpire = { task.cancel() }
        #else
        _ = task
        #endif
    }

    #if os(iOS)
    /// Time to finish in the background; handed back when done or when iOS says time is up.
    @MainActor private final class BackgroundTime {
        private var id: UIBackgroundTaskIdentifier = .invalid
        var onExpire: (() -> Void)?
        init(name: String) {
            id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
                MainActor.assumeIsolated { self?.onExpire?(); self?.end() }
            }
        }
        func end() {
            guard id != .invalid else { return }
            UIApplication.shared.endBackgroundTask(id)
            id = .invalid
        }
    }
    #endif

    /// Tries a failed transcript again.
    public func retryTranscript(blockID: String) {
        flushAndWait()
        guard (try? graph.retryTranscript(blockID: blockID)) == true else { return }
        databaseChanged()
        transcribe(blockID: blockID)
    }

    /// Starts or stops recording a voice note (iPhone).
    public func toggleRecording() {
        #if os(iOS)
        Task { @MainActor in
            do { try await VoiceRecorder.shared.toggle() } catch { show(error.localizedDescription) }
        }
        #endif
    }
}
