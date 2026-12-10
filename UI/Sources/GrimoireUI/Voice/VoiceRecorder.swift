#if os(iOS)
import ActivityKit
import AVFoundation
import Foundation
import GrimoireCore
import Observation
import Speech

/// What the Lock Screen and Dynamic Island show while a voice note is recording (drawn by the widget extension).
public struct VoiceRecordingAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable { public var startedAt: Date; public init(startedAt: Date) { self.startedAt = startedAt } }
    public init() {}
}

/// Records voice notes. It needs no graph: a finished recording goes into `ready/` and `onReady` is told, so the app files it
/// (a recording started from the Action Button or a control may finish before the app has a window: then it is filed straight
/// into the graph at `graphFolder`, and transcribed when the app next opens). It records uncompressed CAF, which stays readable
/// when cut off (a crash); filing turns it into the small AAC file that is kept and synced.
/// Recording carries on with the screen locked or the app in the background (the `audio` background mode); an interruption
/// such as a call ends it and keeps what was recorded.
@MainActor @Observable
public final class VoiceRecorder: NSObject {
    public static let shared = VoiceRecorder()

    public enum Failure: LocalizedError {
        case micNotAllowed
        public var errorDescription: String? { "Grimoire can't use the microphone. Turn it on in Settings → Grimoire." }
    }

    /// When the current recording began; nil when not recording.
    public private(set) var startedAt: Date?
    public var isRecording: Bool { startedAt != nil }
    /// Called on the main actor after a recording lands in `ready/`.
    @ObservationIgnored public var onReady: (() -> Void)?
    /// The graph to file into when no app window has the graph open (set by the app at launch).
    @ObservationIgnored public var graphFolder: URL?
    @ObservationIgnored private var starting = false

    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var activity: Activity<VoiceRecordingAttributes>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    /// Where recordings wait: the one in progress at the top, finished ones in `ready/`, named by their start time.
    public nonisolated static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Recordings")
    public nonisolated static var readyFolder: URL { folder.appendingPathComponent("ready") }

    /// 16-bit mono at 16 kHz while recording (about 1.9 MB a minute, only until it is filed).
    static let settings: [String: Any] = [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
    ]

    override private init() { super.init() }

    public func toggle() async throws { if isRecording { stop() } else { try await start() } }

    public func start() async throws {
        guard !isRecording, !starting else { return }
        starting = true
        defer { starting = false }
        guard await AVAudioApplication.requestRecordPermission() else { throw Failure.micNotAllowed }
        // Before iOS 26 transcripts come from the older recogniser, which needs its own permission: asked now, at first use,
        // rather than in the middle of transcribing. iOS 26's SpeechTranscriber runs on the device and needs none.
        if VoiceTranscriber.needsSpeechPermission, SFSpeechRecognizer.authorizationStatus() == .notDetermined {
            _ = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } }
        }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .spokenAudio)
        try session.setActive(true)
        try FileManager.default.createDirectory(at: Self.readyFolder, withIntermediateDirectories: true)
        let now = Date()
        let url = Self.folder.appendingPathComponent(VoiceFiling.fileName(startedAt: now))
        let recorder = try AVAudioRecorder(url: url, settings: Self.settings)
        recorder.delegate = self
        guard recorder.record() else { try? session.setActive(false); throw CocoaError(.fileWriteUnknown) }
        self.recorder = recorder
        startedAt = now
        observe(session)
        startActivity(now)
    }

    /// Ends the recording and hands it over; a recording under half a second (a double tap) is dropped. Safe to call more than
    /// once, and after the system has stopped the recorder itself.
    public func stop() {
        guard let recorder, let startedAt else { return }
        let length = Date().timeIntervalSince(startedAt)
        recorder.stop()
        self.recorder = nil
        self.startedAt = nil
        observers.forEach(NotificationCenter.default.removeObserver); observers = []
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        endActivity()
        let url = recorder.url
        if length < 0.5 { try? FileManager.default.removeItem(at: url); return }
        let ready = Self.readyFolder.appendingPathComponent(url.lastPathComponent)
        do { try FileManager.default.moveItem(at: url, to: ready) } catch { return }   // left in place, filed at the next launch
        if let onReady { onReady(); return }
        if let graphFolder, let graph = try? Graph(folder: graphFolder, device: "mac-app") { _ = VoiceFiling.fileReady(into: graph) }
    }

    /// Stops only if `id` is still the recorder in use (not one already stopped, with a new recording since).
    func stop(ifCurrent id: ObjectIdentifier) { if let recorder, ObjectIdentifier(recorder) == id { stop() } }

    /// Recordings left at the top of the folder by a recorder that never stopped (the app was killed): they go to `ready/` too,
    /// and the app files the ones that play.
    public func recoverUnfinished() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil) else { return }
        try? fm.createDirectory(at: Self.readyFolder, withIntermediateDirectories: true)
        let current = recorder?.url.standardizedFileURL
        for f in files where VoiceFiling.isRecording(f) && f.standardizedFileURL != current { try? fm.moveItem(at: f, to: Self.readyFolder.appendingPathComponent(f.lastPathComponent)) }
    }

    private func observe(_ session: AVAudioSession) {
        let center = NotificationCenter.default
        // A call or another app's audio: stop and keep what was recorded.
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: .main) { note in
            let began = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init) == .began
            if began { MainActor.assumeIsolated { VoiceRecorder.shared.stop() } }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { VoiceRecorder.shared.stop() }
        })
    }

    private func startActivity(_ date: Date) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        activity = try? Activity.request(attributes: VoiceRecordingAttributes(),
                                         content: .init(state: .init(startedAt: date), staleDate: nil))
    }

    private func endActivity() {
        guard let activity else { return }
        self.activity = nil
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }
}

extension VoiceRecorder: AVAudioRecorderDelegate {
    /// The system ended the recording itself (an encoder error, the disk filling up): keep what there is. After our own
    /// `stop()` the recorder is already let go, so this does nothing.
    public nonisolated func audioRecorderEncodeErrorDidOccur(_ r: AVAudioRecorder, error _: Error?) {
        let id = ObjectIdentifier(r)
        Task { @MainActor in VoiceRecorder.shared.stop(ifCurrent: id) }
    }

    public nonisolated func audioRecorderDidFinishRecording(_ r: AVAudioRecorder, successfully _: Bool) {
        let id = ObjectIdentifier(r)
        Task { @MainActor in VoiceRecorder.shared.stop(ifCurrent: id) }
    }
}
#endif
