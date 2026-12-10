import AVFoundation
import Foundation
import GrimoireCore

/// Turns finished recordings into voice-note blocks: each is compressed to AAC (mono, 32 kbit/s: about 270 KB a minute),
/// imported into the graph's assets and added to the end of the journal of the day it was recorded.
public enum VoiceFiling {
    /// `<start time>-<random>.caf`: the start time stamps the note; the random part keeps two recordings in one second apart.
    static func fileName(startedAt: Date) -> String {
        "\(Int(startedAt.timeIntervalSince1970))-\(UUID().uuidString.prefix(8).lowercased()).caf"
    }

    static func isRecording(_ url: URL) -> Bool { ["caf", "m4a"].contains(url.pathExtension.lowercased()) }

    static func startedAt(_ url: URL) -> Date? {
        url.deletingPathExtension().lastPathComponent.split(separator: "-").first.flatMap { Double($0) }.map { Date(timeIntervalSince1970: $0) }
    }

    /// Writes `source` as AAC to `target` and returns its length in seconds. Reads what there is of a recording cut off mid-way.
    static func compress(_ source: URL, to target: URL) throws -> TimeInterval {
        let input = try AVAudioFile(forReading: source)
        let format = input.processingFormat
        let output = try AVAudioFile(forWriting: target, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount, AVEncoderBitRateKey: 32000,
        ], commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16384) else { throw CocoaError(.fileReadUnknown) }
        var frames: AVAudioFramePosition = 0
        while true {
            do { try input.read(into: buffer) } catch { if frames > 0 { break } else { throw error } }   // a cut-off tail ends it
            if buffer.frameLength == 0 { break }
            try output.write(from: buffer)
            frames += AVAudioFramePosition(buffer.frameLength)
        }
        output.close()
        return Double(frames) / format.sampleRate
    }

    /// Block ids of voice notes recorded on this device: only these are transcribed here without being asked.
    static var recordedHere: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "voice.recordedHere") ?? []) }
        set { UserDefaults.standard.set(Array(newValue.suffix(500)), forKey: "voice.recordedHere") }
    }

    /// Files every recording waiting in `folder`. A recording that can't be read stays where it is (never deleted) and is
    /// counted in `unreadable`.
    @discardableResult
    public static func fileReady(into graph: Graph, from folder: URL? = nil) -> (filed: [String], unreadable: Int) {
        let fm = FileManager.default
        #if os(iOS)
        let folder = folder ?? VoiceRecorder.readyFolder
        #else
        guard let folder else { return ([], 0) }
        #endif
        let files = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter(isRecording).sorted { $0.lastPathComponent < $1.lastPathComponent }
        var filed: [String] = []
        var unreadable = 0
        for file in files {
            let m4a = fm.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
            defer { try? fm.removeItem(at: m4a) }
            do {
                let duration = try compress(file, to: m4a)
                guard duration >= 0.5 else { try? fm.removeItem(at: file); continue }
                let id = try graph.addVoiceNote(audio: m4a, duration: duration, recordedAt: startedAt(file) ?? Date())
                try? fm.removeItem(at: file)
                filed.append(id)
            } catch {
                NSLog("Grimoire: couldn't file the recording %@: %@", file.lastPathComponent, error.localizedDescription)
                unreadable += 1
            }
        }
        recordedHere.formUnion(filed)
        return (filed, unreadable)
    }
}
