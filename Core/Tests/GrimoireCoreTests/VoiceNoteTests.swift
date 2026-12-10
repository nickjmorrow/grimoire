import Foundation
import GRDB
import Testing
@testable import GrimoireCore

@Suite struct VoiceNoteTests {
    private let hash = String(repeating: "ab", count: 32)

    @Test func firstLineCarriesTimeLengthAndRecording() {
        let text = VoiceNote.text(time: "9:41 AM", duration: 155, assetPath: "assets/\(hash).m4a")
        #expect(text == "Voice note · 9:41 AM · 2:35 ![audio](assets/\(hash).m4a)\nTranscribing…")
        let info = VoiceNote.info(in: text)
        #expect(info == VoiceNote.Info(assetPath: "assets/\(hash).m4a", duration: "2:35", state: .pending, paragraphs: []))
    }

    @Test func durationsReadLikeAClock() {
        #expect(VoiceNote.formatDuration(7) == "0:07")
        #expect(VoiceNote.formatDuration(155.4) == "2:35")
        #expect(VoiceNote.formatDuration(3723) == "1:02:03")
    }

    @Test func ordinaryBlocksAreNotVoiceNotes() {
        #expect(VoiceNote.info(in: "Walked to the [[Garden]]") == nil)
        #expect(VoiceNote.info(in: "![photo](assets/\(hash).png)") == nil)
    }

    @Test func longPausesStartNewParagraphsAndWordsStayAsSpoken() {
        let segments = [
            VoiceNote.Segment(text: "the tomatoes are", start: 0, end: 1.2),
            VoiceNote.Segment(text: "um coming in", start: 1.4, end: 2.5),
            VoiceNote.Segment(text: "Next, the shed.", start: 5.0, end: 6.0),
            VoiceNote.Segment(text: "  ", start: 6.1, end: 6.2),
        ]
        #expect(VoiceNote.paragraphs(segments) == ["the tomatoes are um coming in", "Next, the shed."])
        #expect(VoiceNote.paragraphs(segments, pause: 10) == ["the tomatoes are um coming in Next, the shed."])
        #expect(VoiceNote.paragraphs([]) == [])
    }

    @Test func onlyTheStateLineIsReplaced() {
        let text = VoiceNote.text(time: "9:41 AM", duration: 5, assetPath: "assets/\(hash).m4a")
        let filled = VoiceNote.filling(text, with: ["one", "two"])
        #expect(filled?.components(separatedBy: "\n").dropFirst() == ["one", "two"])
        #expect(VoiceNote.info(in: filled!)?.paragraphs == ["one", "two"])
        #expect(VoiceNote.filling(filled!, with: ["again"]) == nil, "a transcribed note isn't overwritten")
        #expect(VoiceNote.filling(text, with: [])?.hasSuffix("\n(no words heard)") == true)
        let failed = VoiceNote.failing(text)!
        #expect(VoiceNote.info(in: failed)?.state == .failed)
        #expect(VoiceNote.retrying(failed) == text)
        #expect(VoiceNote.filling(failed, with: ["late"]) != nil, "a failed note can still be filled")
    }

    @Test func recordingBecomesANewBlockAtTheEndOfTodaysJournal() throws {
        let g = try makeGraph()
        let tz = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_765_000_000)
        let page = try g.ensureJournal(JournalDate.today(in: tz, now: now), author: .me)
        try g.perform([.insertBlock(id: "b1", pageID: page, parentID: nil, orderKey: "m", text: "Written earlier")], author: .me)
        let audio = FileManager.default.temporaryDirectory.appendingPathComponent("sample-\(UUID().uuidString).m4a")
        try Data("not really audio".utf8).write(to: audio)

        let id = try g.addVoiceNote(audio: audio, duration: 12, recordedAt: now, timeZone: tz)
        let blocks = try g.db.read { try Block.filter(Column("page_id") == page).order(Column("order_key")).fetchAll($0) }
        #expect(blocks.map(\.id) == ["b1", id])
        #expect(blocks[0].text == "Written earlier", "the existing block is untouched")
        let info = try #require(VoiceNote.info(in: blocks[1].text))
        #expect(info.state == .pending && info.duration == "0:12")
        #expect(FileManager.default.fileExists(atPath: g.assetFile(info.assetPath).path))
        #expect(try g.pendingVoiceNotes().map(\.blockID) == [id])

        #expect(try g.fillTranscript(blockID: id, paragraphs: ["A made-up sentence about the garden"]))
        #expect(try g.pendingVoiceNotes().isEmpty)
        let hits = try g.search("garden", limit: 10)
        #expect(hits.contains { $0.blockID == id }, "the transcript is searchable")
        #expect(try !g.fillTranscript(blockID: id, paragraphs: ["overwrite"]))
    }

    @Test func anEditorsStaleCopyKeepsTheTranscript() {
        let pending = VoiceNote.text(time: "9:41 AM", duration: 5, assetPath: "assets/\(hash).m4a")
        let filled = VoiceNote.filling(pending, with: ["Seven pebbles.", "Then the kettle."])!
        let edited = pending.replacingOccurrences(of: "Voice note", with: "Voice note #garden")
        let merged = VoiceNote.keepingTranscript(editor: edited, database: filled)
        #expect(merged == filled.replacingOccurrences(of: "Voice note", with: "Voice note #garden"))
        #expect(VoiceNote.keepingTranscript(editor: filled, database: filled) == nil)
        #expect(VoiceNote.keepingTranscript(editor: pending, database: pending) == nil)
    }

    @Test func aTranscriptNeverOverwritesAnEditedBlock() throws {
        let g = try makeGraph()
        let audio = FileManager.default.temporaryDirectory.appendingPathComponent("sample-\(UUID().uuidString).m4a")
        try Data("x".utf8).write(to: audio)
        let id = try g.addVoiceNote(audio: audio, duration: 3)
        let edited = try g.db.read { try Block.fetchOne($0, key: id)! }.text.replacingOccurrences(of: VoiceNote.pending, with: "my own words")
        try g.perform([.editText(blockID: id, text: edited)], author: .me)
        #expect(try !g.fillTranscript(blockID: id, paragraphs: ["machine words"]))
        #expect(try g.db.read { try Block.fetchOne($0, key: id)! }.text == edited)
    }
}
