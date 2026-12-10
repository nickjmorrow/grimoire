import GrimoireCore
import SharedUI
import SwiftUI

struct PaneView: View {
    let store: GraphStore
    let pane: Pane

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(ThemeColor.line)
            #if os(iOS)
            if let started = VoiceRecorder.shared.startedAt { RecordingBar(store: store, startedAt: started) }
            #endif
            content
        }
        .screenSurface()
        .overlay(alignment: .top) {
            if store.panes.count > 1 && store.focusedPaneID == pane.id {
                Rectangle().fill(ThemeColor.accent).frame(height: 2)
            }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded { store.focusedPaneID = pane.id })
    }

    private var title: String {
        switch pane.location {
        case .journals: return "Journals"
        case .allPages: return "All pages"
        case .tags: return "Tags"
        case .review: return "Review"
        case .search(let q): return q.isEmpty ? "Search" : "Search: \(q)"
        case .page(let id):
            guard let p = store.page(id: id) else { return "Missing page" }
            return p.kind == .journal ? (p.journalDate.flatMap(JournalDate.init(iso:))?.longTitle ?? p.title) : p.title
        }
    }

    private var isTodaysJournal: Bool {
        guard case .page(let id) = pane.location else { return false }
        return id == JournalDate.today().pageID
    }

    private var header: some View {
        HStack(spacing: Space.xs) {
            IconButton(symbol: "sidebar.left", label: "Sidebar", store: store) { store.sidebarVisible.toggle() }
            IconButton(symbol: "chevron.left", label: "Back", store: store, enabled: pane.canGoBack) { store.back(in: pane.id) }
            IconButton(symbol: "chevron.right", label: "Forward", store: store, enabled: pane.canGoForward) { store.forward(in: pane.id) }
            Text(title).appText(.barTitle, weight: .medium).lineLimit(1)
                .foregroundStyle(ThemeColor.dim).padding(.leading, 6)
            Spacer()
            if case .page(let id) = pane.location, let p = store.page(id: id) {
                IconButton(symbol: p.favorite ? "star.fill" : "star", label: p.favorite ? "Remove from Favorites" : "Add to Favorites", store: store) { store.toggleFavorite(pageID: id) }
            }
            SyncBadge(store: store)
            #if os(iOS)
            if pane.location == .journals || isTodaysJournal {
                IconButton(symbol: VoiceRecorder.shared.isRecording ? "stop.circle.fill" : "mic", label: VoiceRecorder.shared.isRecording ? "Stop Recording" : "Record a Voice Note",
                           store: store) { store.toggleRecording() }
            }
            #endif
            IconButton(symbol: "magnifyingglass", label: "Search", store: store) { store.showPalette(.all) }
            if !store.compact {
                IconButton(symbol: "rectangle.split.2x1", label: "Open in New Pane", store: store, enabled: store.panes.count < GraphStore.maxPanes) {
                    store.open(pane.location, newPane: true)
                }
            }
            if store.panes.count > 1, !store.compact { IconButton(symbol: "xmark", label: "Close Pane", store: store) { store.closePane(pane.id) } }
        }
        .padding(.horizontal, store.compact ? Space.xs : Space.s).frame(height: store.compact ? Target.minimum : 38)
        // A bar, like the system's own, stops growing past the largest standard text size: its glyphs sit in fixed circles.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    @ViewBuilder private var content: some View {
        switch pane.location {
        case .journals: JournalsView(store: store)
        case .page(let id): PageView(store: store, pageID: id).id(id)
        case .allPages: AllPagesView(store: store, paneID: pane.id)
        case .tags: TagsView(store: store, paneID: pane.id)
        case .review(let page, let block): ReviewView(store: store, page: page, block: block).id("\(page ?? "")|\(block ?? "")")
        case .search(let q): SearchResultsView(store: store, query: q, paneID: pane.id)
        }
    }
}
