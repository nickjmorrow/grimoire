import Foundation
import GRDB

/// A voice note is one block on a journal: a first line with the time, the length and the recording,
/// then the transcript, one paragraph a line. Everything but the audio is plain text, so search, references,
/// the mirror, the CLI and the MCP tools read the transcript with no change of their own:
///
///     Voice note · 9:41 AM · 2:35 ![audio](assets/<sha256>.m4a)
///     First paragraph as it was spoken.
///     A second one, after a long pause.
///
/// Until the transcript is ready the second line is `pending`; if transcribing fails it is `failed`, and
/// retrying turns it back into `pending`. Only that one line is ever replaced, so an edit made to the block
/// meanwhile is never overwritten.
public enum VoiceNote {
    public static let pending = "Transcribing…"
    public static let failed = "Transcription failed"
    /// What the transcript says when the recording held no words.
    public static let silent = "(no words heard)"
    /// The link's label, which marks the link as a voice note's recording.
    public static let label = "audio"
    /// A pause this long (seconds) or longer starts a new paragraph.
    public static let paragraphPause: TimeInterval = 2

    public enum TranscriptState: Equatable, Sendable { case pending, failed, done }

    public struct Info: Equatable, Sendable {
        /// The recording's path inside the graph folder: `assets/<sha256>.m4a`.
        public var assetPath: String
        /// "2:35" as written on the first line.
        public var duration: String
        public var state: TranscriptState
        /// The transcript's paragraphs (empty while pending or failed).
        public var paragraphs: [String]
    }

    /// The block's text right after recording, with the transcript still to come.
    public static func text(time: String, duration: TimeInterval, assetPath: String) -> String {
        "Voice note · \(time) · \(formatDuration(duration)) ![\(label)](\(assetPath))\n\(pending)"
    }

    /// "9:41 AM" in the reader's own clock style.
    public static func time(_ date: Date, timeZone: TimeZone = .current, locale: Locale = .current) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        style.timeZone = timeZone
        return date.formatted(style)
    }

    /// "0:07", "2:35", "1:02:03".
    public static func formatDuration(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded()))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    /// The voice note in a block's text, or nil when the block isn't one.
    public static func info(in text: String) -> Info? {
        let lines = text.components(separatedBy: "\n")
        guard let first = lines.first else { return nil }
        // The link's label is `label` ("audio").
        guard let link = first.firstMatch(of: #/!\[audio\]\((assets\/[0-9a-f]{64}\.[a-z0-9]+)\)/#) else { return nil }
        let path = String(link.1)
        let duration = first.firstMatch(of: #/ · (\d+:\d{2}(?::\d{2})?) !\[/#).map { String($0.1) } ?? ""
        let rest = Array(lines.dropFirst())
        let state: TranscriptState = rest.first == pending ? .pending : rest.first == failed ? .failed : .done
        return Info(assetPath: path, duration: duration, state: state, paragraphs: state == .done ? rest.filter { !$0.isEmpty } : [])
    }

    /// One recognised stretch of speech and where it sits in the recording.
    public struct Segment: Equatable, Sendable {
        public var text: String
        public var start: TimeInterval
        public var end: TimeInterval
        public init(text: String, start: TimeInterval, end: TimeInterval) { self.text = text; self.start = start; self.end = end }
    }

    /// The segments joined as spoken, a new paragraph wherever the speaker paused for `pause` seconds or more.
    /// The words are kept exactly as recognised: nothing is tidied, reworded or dropped.
    public static func paragraphs(_ segments: [Segment], pause: TimeInterval = paragraphPause) -> [String] {
        var out: [String] = []
        var current = ""
        var lastEnd: TimeInterval?
        for s in segments.sorted(by: { $0.start < $1.start }) {
            let words = s.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !words.isEmpty else { continue }
            if let lastEnd, s.start - lastEnd >= pause, !current.isEmpty { out.append(current); current = "" }
            current = current.isEmpty ? words : current + " " + words
            lastEnd = max(lastEnd ?? s.end, s.end)
        }
        if !current.isEmpty { out.append(current) }
        return out.map { $0.replacingOccurrences(of: "\n", with: " ") }
    }

    /// The text with its pending or failed line replaced by `paragraphs` (or `silent` when there are none);
    /// nil when the block is no longer waiting for a transcript.
    public static func filling(_ text: String, with paragraphs: [String]) -> String? {
        replacingStateLine(in: text, from: [pending, failed], with: paragraphs.isEmpty ? [silent] : paragraphs)
    }

    /// An editor's copy of a voice note that still says "Transcribing…" (or failed), saved after the transcript landed in the
    /// database: the editor's text with the database's transcript in place of its state line, so saving it keeps both his
    /// edits and the transcript. nil when there is nothing to keep (the editor's copy is current, or it's another recording).
    public static func keepingTranscript(editor: String, database: String) -> String? {
        guard let mine = info(in: editor), mine.state != .done, let theirs = info(in: database), theirs.state == .done,
              mine.assetPath == theirs.assetPath else { return nil }
        let lines = database.components(separatedBy: "\n").dropFirst()
        return replacingStateLine(in: editor, from: [pending, failed], with: Array(lines))
    }

    /// The text with its pending line marked failed; nil when it isn't pending.
    public static func failing(_ text: String) -> String? { replacingStateLine(in: text, from: [pending], with: [failed]) }

    /// The text with its failed line back to pending, to transcribe again; nil when it hasn't failed.
    public static func retrying(_ text: String) -> String? { replacingStateLine(in: text, from: [failed], with: [pending]) }

    private static func replacingStateLine(in text: String, from states: [String], with lines: [String]) -> String? {
        var all = text.components(separatedBy: "\n")
        guard info(in: text) != nil, all.count >= 2, states.contains(all[1]) else { return nil }
        all.replaceSubrange(1...1, with: lines)
        return all.joined(separator: "\n")
    }
}

extension Graph {
    /// Files a recording as a new voice-note block at the end of the day's journal, its transcript pending.
    /// The recording is copied into `assets/` (and synced like any asset); the block id is returned.
    @discardableResult
    public func addVoiceNote(audio url: URL, duration: TimeInterval, recordedAt date: Date = Date(),
                             timeZone: TimeZone = .current, author: Author = .me) throws -> String {
        let asset = try importAsset(from: url, author: author)
        let ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension.lowercased()
        let path = "assets/\(asset.hash).\(ext)"
        let pageID = try ensureJournal(JournalDate.today(in: timeZone, now: date), author: author)
        let last = try db.read {
            try String.fetchOne($0, sql: "SELECT order_key FROM blocks WHERE page_id = ? AND parent_id IS NULL ORDER BY order_key DESC LIMIT 1",
                                arguments: [pageID])
        }
        let id = UUID().uuidString.lowercased()
        let text = VoiceNote.text(time: VoiceNote.time(date, timeZone: timeZone), duration: duration, assetPath: path)
        try perform([.insertBlock(id: id, pageID: pageID, parentID: nil, orderKey: OrderKey.between(last, nil), text: text)], author: author)
        return id
    }

    /// Puts the transcript in place of the voice note's pending (or failed) line. False, and nothing written,
    /// when the block is gone or no longer waiting for one.
    @discardableResult
    public func fillTranscript(blockID: String, paragraphs: [String], author: Author = .me) throws -> Bool {
        try updateVoiceNote(blockID, author: author) { VoiceNote.filling($0, with: paragraphs) }
    }

    /// Marks a voice note's transcript as failed, so it can be retried.
    @discardableResult
    public func failTranscript(blockID: String, author: Author = .me) throws -> Bool {
        try updateVoiceNote(blockID, author: author, VoiceNote.failing)
    }

    /// Turns a failed transcript back to pending, to transcribe again.
    @discardableResult
    public func retryTranscript(blockID: String, author: Author = .me) throws -> Bool {
        try updateVoiceNote(blockID, author: author, VoiceNote.retrying)
    }

    /// Voice notes still waiting for a transcript (for example after the app was closed mid-way).
    public func pendingVoiceNotes() throws -> [(blockID: String, assetPath: String)] {
        try db.read { db in
            try Block.filter(sql: "text LIKE ?", arguments: ["%](assets/%\n\(VoiceNote.pending)%"]).fetchAll(db)
                .compactMap { b in VoiceNote.info(in: b.text).flatMap { $0.state == .pending ? (b.id, $0.assetPath) : nil } }
        }
    }

    /// Where a block's `assets/…` path lives on this device.
    public func assetFile(_ path: String) -> URL { folder.appendingPathComponent(path) }

    private func updateVoiceNote(_ blockID: String, author: Author, _ change: (String) -> String?) throws -> Bool {
        guard let block = try db.read({ try Block.fetchOne($0, key: blockID) }), let text = change(block.text) else { return false }
        try perform([.editText(blockID: blockID, text: text)], author: author)
        return true
    }
}
