#if os(macOS)
import AppKit
import Foundation
import GrimoireCore
import SharedUI
import SwiftUI
import Testing
@testable import GrimoireUI

/// Renders the journals, a page and the lists from a made-up graph (never real notes) into UI/.snapshots, to compare with the design:
///   GRIMOIRE_SNAPSHOTS=1 swift test --package-path UI --filter QuietStudioSnapshotTests
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["GRIMOIRE_SNAPSHOTS"] != nil)) @MainActor struct QuietStudioSnapshotTests {
    private func sampleGraph() throws -> (Graph, today: String, garden: String) {
        let g = try Graph(folder: FileManager.default.temporaryDirectory.appendingPathComponent("quiet-\(UUID().uuidString)"), device: "shot")
        let today = JournalDate.today()
        let todayID = try g.ensureJournal(today, author: .me)
        let yesterdayID = try g.ensureJournal(today.adding(days: -1), author: .me)
        let garden = Graph.pageID(forTitle: "Garden"), reading = Graph.pageID(forTitle: "Reading list")
        func block(_ id: String, _ page: String, _ parent: String?, _ key: String, _ text: String) -> Op {
            .insertBlock(id: id, pageID: page, parentID: parent, orderKey: key, text: text)
        }
        try g.perform([
            .createPage(id: garden, title: "Garden", kind: .page, journalDate: nil),
            .createPage(id: reading, title: "Reading list", kind: .page, journalDate: nil),
            .setFavorite(pageID: garden, favorite: true, order: nil),
            .setFavorite(pageID: reading, favorite: true, order: nil),
            block("t1", todayID, nil, "a", "Rain all day, good for reading"),
            block("t2", todayID, nil, "b", "TODO water the [[Tomatoes]] #garden"),
            block("t3", todayID, nil, "c", "Finished chapter 3 of [[Designing Data-Intensive Applications]] #reading"),
            block("t4", todayID, "t3", "a", "Replication: leader, follower, lag"),
            block("t5", todayID, nil, "d", "Call about the bike tune-up"),
            block("t6", todayID, nil, "e", "New gloves for the garden"),
            block("y1", yesterdayID, nil, "a", "Walked to the [[Garden]]"),
            block("y2", yesterdayID, nil, "b", "DONE order seed packets"),
            block("y3", yesterdayID, nil, "c", "Idea: a shelf for the hallway #home"),
            block("y4", yesterdayID, "y3", "a", "Measure the wall first"),
            block("g1", garden, nil, "a", "Beds"),
            block("g2", garden, "g1", "a", "TODO water the [[Tomatoes]] #garden"),
            block("g3", garden, "g1", "b", "Compost"),
            block("g4", garden, nil, "b", "Tools\nkind:: shed"),
        ], author: .me)
        return (g, todayID, garden)
    }

    @Test func journalsDark() async throws {
        let (g, _, _) = try sampleGraph()
        let app = HeadlessApp(graph: g, size: NSSize(width: 1240, height: 760), theme: "Midnight Sun")
        await app.settle(1.0)
        let tv = try #require(app.textViews().first)
        app.focus(tv)
        let ranges = OutlineStorage.rowRanges(in: tv.textStorage!)
        tv.setSelectedRange(NSRange(location: ranges[2].location + 18, length: 0))
        await app.settle(0.6)
        #expect(tv.highlights.editing != nil, "the block being edited is highlighted")
        app.snapshot("quiet-journals-dark")
    }

    @Test func pageLight() async throws {
        let (g, _, garden) = try sampleGraph()
        let app = HeadlessApp(graph: g, size: NSSize(width: 1240, height: 760), theme: "Midnight Sun Light")
        app.store.open(.page(garden))
        await app.settle(1.0)
        app.snapshot("quiet-page-light")
        app.store.showPalette(.all)
        await app.settle(0.5)
        app.type("Gar")
        await app.settle(0.6)
        app.snapshot("quiet-palette-light")
    }

    @Test func journalsLightAndPageDark() async throws {
        let (g, _, garden) = try sampleGraph()
        let light = HeadlessApp(graph: g, size: NSSize(width: 1240, height: 760), theme: "Midnight Sun Light")
        await light.settle(1.0)
        light.snapshot("quiet-journals-light")
        let dark = HeadlessApp(graph: g, size: NSSize(width: 1240, height: 760), theme: "Midnight Sun")
        dark.store.open(.page(garden))
        await dark.settle(1.0)
        dark.snapshot("quiet-page-dark")
    }

    /// Voice notes on today's journal: one transcribed (its player under it), one whose transcript failed (Retry), in the
    /// editor and as a search result. The recording is the made-up fixture.
    @Test func voiceNotesDark() async throws {
        let (g, _, _) = try sampleGraph()
        let sample = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/voice-sample.m4a")
        let done = try g.addVoiceNote(audio: sample, duration: 8.6)
        try g.fillTranscript(blockID: done, paragraphs: ["The garden gnome counted seven blue pebbles by the pond.", "Tomorrow the copper kettle sings at noon."])
        let failed = try g.addVoiceNote(audio: sample, duration: 8.6)
        try g.failTranscript(blockID: failed)
        let app = HeadlessApp(graph: g, size: NSSize(width: 1240, height: 900), theme: "Midnight Sun")
        await app.settle(1.2)
        let tv = try #require(app.textViews().first)
        #expect(tv.highlights.voiceNotes.count == 2)
        app.snapshot("quiet-voice-notes-dark")
        app.store.open(.search("kettle"))
        await app.settle(0.8)
        app.snapshot("quiet-voice-search-dark")
    }

    /// All pages, Tags and Search as SharedUI list rows, and the references with the unlinked group open.
    @Test func listsDark() async throws {
        let (g, _, garden) = try sampleGraph()
        let app = HeadlessApp(graph: g, size: NSSize(width: 1240, height: 760), theme: "Midnight Sun")
        for (location, name) in [(Location.allPages, "quiet-all-pages-dark"), (.tags, "quiet-tags-dark"), (.search("water"), "quiet-search-dark")] {
            app.store.open(location)
            await app.settle(1.0)
            app.snapshot(name)
        }
        app.store.settingsVisible = true
        await app.settle(0.8)
        app.snapshot("quiet-sync-settings-dark")
        app.store.settingsVisible = false
        // The references on their own, with the unlinked group open (a hidden window doesn't take clicks).
        let refs = NSHostingView(rootView: ReferencesView(store: app.store, pageID: garden, showUnlinked: true)
            .padding(Space.xl).frame(width: 780, height: 560, alignment: .top).background(ThemeColor.card)
            .sharedTheme(app.store.theme.shared).preferredColorScheme(.dark))
        app.window.contentView = refs
        app.window.setContentSize(NSSize(width: 780, height: 560))
        refs.frame = NSRect(x: 0, y: 0, width: 780, height: 560)
        await app.settle(1.0)
        refs.layoutSubtreeIfNeeded()
        let rep = try #require(refs.bitmapImageRepForCachingDisplay(in: refs.bounds))
        refs.cacheDisplay(in: refs.bounds, to: rep)
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(".snapshots")
        try rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("quiet-references-dark.png"))
    }
}
#endif
