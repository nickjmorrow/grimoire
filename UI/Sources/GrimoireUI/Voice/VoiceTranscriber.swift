import AVFoundation
import Foundation
import GrimoireCore
import Speech

/// Turns a recording into text on this device. The audio is never sent anywhere: on iOS and macOS 26 and later Apple's
/// `SpeechTranscriber` runs on the device by design (its language model may be downloaded once, the audio isn't); before that
/// `SFSpeechRecognizer` is used with on-device recognition required, and a language it can't do on the device is an error.
public enum VoiceTranscriber {
    public enum Failure: LocalizedError {
        case notAllowed, unsupportedLanguage(String), unreadable

        public var errorDescription: String? {
            switch self {
            case .notAllowed: "Speech recognition is turned off for Grimoire in Settings"
            case let .unsupportedLanguage(id): "This device can't transcribe \(id) on its own"
            case .unreadable: "The recording couldn't be read"
            }
        }
    }

    /// True when transcripts come from `SFSpeechRecognizer` (before iOS and macOS 26), which asks for its own permission.
    public static var needsSpeechPermission: Bool {
        if #available(iOS 26, macOS 26, *), SpeechTranscriber.isAvailable { return false }
        return true
    }

    /// The recognised speech with its times, as recognised: nothing is tidied or reworded.
    public static func transcribe(_ url: URL, locale: Locale = .current) async throws -> [VoiceNote.Segment] {
        if #available(iOS 26, macOS 26, *), SpeechTranscriber.isAvailable {
            return try await analyze(url, locale: locale)
        }
        return try await recognize(url, locale: locale)
    }

    @available(iOS 26, macOS 26, *)
    private static func analyze(_ url: URL, locale: Locale) async throws -> [VoiceNote.Segment] {
        guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            throw Failure.unsupportedLanguage(locale.identifier)
        }
        let transcriber = SpeechTranscriber(locale: supported, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
        if let install = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await install.downloadAndInstall()
        }
        let file: AVAudioFile
        do { file = try AVAudioFile(forReading: url) } catch { throw Failure.unreadable }
        let collect = Task { () throws -> [VoiceNote.Segment] in
            var out: [VoiceNote.Segment] = []
            for try await result in transcriber.results { out += segments(result.text, fallback: result.range) }
            return out
        }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        do {
            if let end = try await analyzer.analyzeSequence(from: file) { try await analyzer.finalizeAndFinish(through: end) }
            else { await analyzer.cancelAndFinishNow() }
        } catch {
            collect.cancel()
            throw error
        }
        return try await collect.value
    }

    /// One result's text split where the words inside it have a long pause between them; the text itself is kept exactly
    /// (each piece is the result's own characters, so its spaces and punctuation stay where the recogniser put them).
    @available(iOS 26, macOS 26, *)
    static func segments(_ text: AttributedString, fallback: CMTimeRange, pause: TimeInterval = VoiceNote.paragraphPause) -> [VoiceNote.Segment] {
        var out: [VoiceNote.Segment] = []
        var current = ""
        var start: TimeInterval?
        var end: TimeInterval?
        for run in text.runs {
            let piece = String(text[run.range].characters)
            if let range = run.audioTimeRange, range.isValid {
                let s = range.start.seconds, e = range.end.seconds
                if let end, s - end >= pause, !current.isEmpty {
                    out.append(VoiceNote.Segment(text: current, start: start ?? s, end: end))
                    current = ""; start = nil
                }
                if start == nil { start = s }
                end = max(end ?? e, e)
            }
            current += piece
        }
        if !current.isEmpty {
            out.append(VoiceNote.Segment(text: current, start: start ?? fallback.start.seconds, end: end ?? fallback.end.seconds))
        }
        return out
    }

    private static func recognize(_ url: URL, locale: Locale) async throws -> [VoiceNote.Segment] {
        let status = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } }
        guard status == .authorized else { throw Failure.notAllowed }
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.supportsOnDeviceRecognition else {
            throw Failure.unsupportedLanguage(locale.identifier)
        }
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        request.addsPunctuation = true
        let box = TaskBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<[VoiceNote.Segment], Error>) in
                let once = Once(c)
                box.task = recognizer.recognitionTask(with: request) { result, error in
                    if let error { once.resume(throwing: error); return }
                    guard let result, result.isFinal else { return }
                    once.resume(returning: result.bestTranscription.segments.map {
                        VoiceNote.Segment(text: $0.substring, start: $0.timestamp, end: $0.timestamp + $0.duration)
                    })
                }
            }
        } onCancel: { box.task?.cancel() }
    }

    private final class TaskBox: @unchecked Sendable { var task: SFSpeechRecognitionTask? }

    /// Resumes a continuation once, however many times the recogniser calls back.
    private final class Once: @unchecked Sendable {
        private var c: CheckedContinuation<[VoiceNote.Segment], Error>?
        private let lock = NSLock()
        init(_ c: CheckedContinuation<[VoiceNote.Segment], Error>) { self.c = c }
        func resume(returning v: [VoiceNote.Segment]) { take()?.resume(returning: v) }
        func resume(throwing e: Error) { take()?.resume(throwing: e) }
        private func take() -> CheckedContinuation<[VoiceNote.Segment], Error>? { lock.lock(); defer { lock.unlock() }; let x = c; c = nil; return x }
    }
}
