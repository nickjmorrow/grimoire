#if os(macOS)
import AppKit
import AVFoundation
import CoreMedia
import Foundation
import GRDB
import GrimoireCore
import Speech
import Testing
@testable import GrimoireUI

/// Voice notes in the editor: room for the player, the recording link hidden outside editing, and (opt-in, since it needs
/// the device's speech model) the transcription pipeline on a made-up sample.
@Suite @MainActor struct VoiceNoteUITests {
    private static let hash = String(repeating: "cd", count: 32)
    private let voice = VoiceNote.text(time: "9:41 AM", duration: 9, assetPath: "assets/\(hash).m4a")
    private static let sample = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/voice-sample.m4a")

    @Test func aVoiceNoteBlockLeavesRoomForItsPlayer() {
        let base = ParagraphStyler.baseAttributes(theme: .midnightSun)
        let plain = OutlineStorage.attributed(doc: OutlineDoc(rows: [OutlineRow(blockID: "a", depth: 0, text: "Plain", collapsed: false)]),
                                              base: base, indent: 22, gutter: 20)
        let note = OutlineStorage.attributed(doc: OutlineDoc(rows: [OutlineRow(blockID: "v", depth: 0, text: voice, collapsed: false)]),
                                             base: base, indent: 22, gutter: 20)
        func spacing(_ s: NSAttributedString) -> CGFloat { (s.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as! NSParagraphStyle).paragraphSpacing }
        #expect(spacing(note) == spacing(plain) + VoiceNotePlayer.reserved)
        #expect(note.attribute(OutlineAttr.voiceNote, at: 0, effectiveRange: nil) != nil)
        #expect(plain.attribute(OutlineAttr.voiceNote, at: 0, effectiveRange: nil) == nil)
    }

    @Test func theRecordingLinkIsHiddenOutsideEditing() {
        let theme = Theme.midnightSun
        let storage = NSMutableAttributedString(string: OutlineStorage.storageText(voice) + "\n", attributes: ParagraphStyler.baseAttributes(theme: theme))
        ParagraphStyler.apply(to: storage, range: NSRange(location: 0, length: storage.length), theme: theme, concealSyntax: true)
        let link = (storage.string as NSString).range(of: "![audio]")
        let font = storage.attribute(.font, at: link.location, effectiveRange: nil) as! NSFont
        #expect(font.pointSize < 1)
        let words = (storage.string as NSString).range(of: "Voice note")
        #expect((storage.attribute(.font, at: words.location, effectiveRange: nil) as! NSFont).pointSize > 5)
    }

    @Test func theEditorReportsWhereThePlayerGoes() {
        let v = makeView([OutlineRow(blockID: "a", depth: 0, text: "Before", collapsed: false),
                          OutlineRow(blockID: "v", depth: 0, text: voice, collapsed: false),
                          OutlineRow(blockID: "b", depth: 0, text: "After", collapsed: false)])
        v.textLayoutManager?.ensureLayout(for: v.textLayoutManager!.documentRange)
        v.updateHighlights(focused: false)
        let slots = v.highlights.voiceNotes
        #expect(slots.count == 1)
        guard let slot = slots.first else { return }
        #expect(slot.blockID == "v" && slot.info.state == .pending && slot.rect.height == VoiceNotePlayer.height)
        // Under the note's own text and above the next block.
        let text = v.textStorage!.string as NSString
        let after = text.range(of: "After")
        let loc = v.textLayoutManager!.textContentManager!.location(v.textLayoutManager!.documentRange.location, offsetBy: after.location)!
        let afterTop = v.textLayoutManager!.textLayoutFragment(for: loc)!.layoutFragmentFrame.minY + v.textContainerOrigin.y
        #expect(slot.rect.maxY <= afterTop)
        #expect(slot.rect.minX > 0)
    }

    @Test func runsWithLongPausesBecomeSeparateParagraphs() {
        guard #available(macOS 26, *) else { return }
        func run(_ s: String, _ start: Double, _ end: Double) -> AttributedString {
            var a = AttributedString(s)
            a.audioTimeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600), end: CMTime(seconds: end, preferredTimescale: 600))
            return a
        }
        let text = run("Seven", 0, 0.4) + run(" pebbles.", 0.4, 1.0) + run(" Then", 4.0, 4.3) + run(" the kettle.", 4.3, 5.0)
        let segments = VoiceTranscriber.segments(text, fallback: CMTimeRange(start: .zero, end: CMTime(seconds: 5, preferredTimescale: 600)))
        #expect(segments.map(\.text) == ["Seven pebbles.", " Then the kettle."])
        #expect(VoiceNote.paragraphs(segments) == ["Seven pebbles.", "Then the kettle."])
    }

    @Test func aRecordingIsCompressedAndFiledEvenWhenCutOff() async throws {
        let fm = FileManager.default
        let ready = fm.temporaryDirectory.appendingPathComponent("ready-\(UUID().uuidString)")
        try fm.createDirectory(at: ready, withIntermediateDirectories: true)
        // The sample as the recorder writes it (16-bit mono CAF), then a copy cut off mid-way as a crash would leave it.
        let whole = ready.appendingPathComponent(VoiceFiling.fileName(startedAt: Date(timeIntervalSince1970: 1_765_000_000)))
        let input = try AVAudioFile(forReading: Self.sample)
        let pcm = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: input.processingFormat.sampleRate, channels: 1, interleaved: true)!
        let out = try AVAudioFile(forWriting: whole, settings: pcm.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let buffer = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: AVAudioFrameCount(input.length))!
        try input.read(into: buffer)
        try out.write(from: buffer)
        out.close()
        let cut = ready.appendingPathComponent(VoiceFiling.fileName(startedAt: Date(timeIntervalSince1970: 1_765_000_100)))
        let bytes = try Data(contentsOf: whole)
        try bytes.prefix(bytes.count / 2).write(to: cut)

        let g = try Graph(folder: fm.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString)"), device: "test")
        let (filed, unreadable) = VoiceFiling.fileReady(into: g, from: ready)
        #expect(filed.count == 2 && unreadable == 0)
        #expect(try fm.contentsOfDirectory(atPath: ready.path).isEmpty, "filed recordings are cleared")
        let notes = try filed.map { id in try #require(VoiceNote.info(in: g.db.read { try Block.fetchOne($0, key: id)! }.text)) }
        #expect(notes[0].duration == "0:09" && notes[1].duration == "0:04")
        // AAC at about 32 kbit/s (the header is a fixed few KB more): about 4 KB a second of audio.
        let asset = AVURLAsset(url: g.assetFile(notes[0].assetPath))
        let rate = try await asset.loadTracks(withMediaType: .audio).first?.load(.estimatedDataRate) ?? 0
        #expect(rate > 16000 && rate < 48000, "\(rate) bit/s")
        #expect(try AVAudioFile(forReading: g.assetFile(notes[0].assetPath)).length > 0)
    }

    @Test func anUnreadableRecordingIsKept() throws {
        let fm = FileManager.default
        let ready = fm.temporaryDirectory.appendingPathComponent("ready-\(UUID().uuidString)")
        try fm.createDirectory(at: ready, withIntermediateDirectories: true)
        let junk = ready.appendingPathComponent(VoiceFiling.fileName(startedAt: Date()))
        try Data("not audio".utf8).write(to: junk)
        let g = try Graph(folder: fm.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString)"), device: "test")
        let result = VoiceFiling.fileReady(into: g, from: ready)
        #expect(result.filed.isEmpty && result.unreadable == 1)
        #expect(fm.fileExists(atPath: junk.path))
    }

    @Test func anEditorSaveKeepsATranscriptThatLandedMeanwhile() throws {
        let g = try Graph(folder: FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString)"), device: "test")
        let id = try g.addVoiceNote(audio: Self.sample, duration: 8.6)
        let pending = try g.db.read { try Block.fetchOne($0, key: id)! }.text
        try g.fillTranscript(blockID: id, paragraphs: ["Seven pebbles."])
        let stale = OutlineDoc(rows: [OutlineRow(blockID: id, depth: 0, text: pending, collapsed: false)])
        let kept = PageEditorModel.keepingTranscripts(stale, graph: g)
        #expect(VoiceNote.info(in: kept.rows[0].text)?.paragraphs == ["Seven pebbles."])
    }

    /// The whole pipeline on the made-up sample (a synthesised voice with a three-second pause). Off by default: it needs this
    /// Mac's on-device speech model. Run it with GRIMOIRE_SPEECH_TESTS=1.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["GRIMOIRE_SPEECH_TESTS"] == "1"))
    func theSampleIsTranscribedOnThisDevice() async throws {
        let segments = try await VoiceTranscriber.transcribe(Self.sample, locale: Locale(identifier: "en_US"))
        let paragraphs = VoiceNote.paragraphs(segments)
        let all = paragraphs.joined(separator: " ").lowercased()
        #expect(all.contains("pebbles") && all.contains("kettle"))
        #expect(paragraphs.count == 2, "the pause splits the transcript: \(paragraphs)")

        let g = try Graph(folder: FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString)"), device: "test")
        let id = try g.addVoiceNote(audio: Self.sample, duration: 8.6)
        #expect(try g.fillTranscript(blockID: id, paragraphs: paragraphs))
        #expect(try g.search("kettle").contains { $0.blockID == id })
    }
}
#endif
