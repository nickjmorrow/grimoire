import GrimoireCore
import SharedUI
import SwiftUI

/// Days that have something in them, newest first, with today always shown: days after today (notes jotted ahead) sit above it.
struct JournalsView: View {
    let store: GraphStore
    @State private var days: [Page] = []
    /// Days loaded at first; `defaults write <bundle-id> perf.journalDays <n>` changes it (a diagnostic knob).
    @State private var limit = max(1, UserDefaults.standard.integer(forKey: "perf.journalDays") == 0 ? 14 : UserDefaults.standard.integer(forKey: "perf.journalDays"))
    @State private var canLoadMore = true
    /// Earlier days are drawn as plain text; only today and the day being edited get a real text view (a stack of them made the window heavy).
    @State private var editing: Set<String> = []
    /// Days currently on screen, and the height each one had when last drawn. A day that scrolls out of view is replaced by an empty
    /// box of that height, so the window only ever holds the few days you can see.
    @State private var onScreen: Set<String> = []
    @State private var heights: [String: CGFloat] = [:]

    var body: some View {
        let today = store.today
        let (later, earlier) = Self.split(days, around: today)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.xl) {
                ForEach(later, id: \.page.id) { day($0.date, pageID: $0.page.id, focus: false) }
                day(today, pageID: today.pageID, focus: true)
                ForEach(earlier, id: \.page.id) { day($0.date, pageID: $0.page.id, focus: false) }
                if canLoadMore {
                    Color.clear.frame(height: 40).onAppear { limit += 14 }
                }
            }
            .readingColumn(compact: store.compact)
        }
        .calmScroll()
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
        .task(id: "\(store.revision)-\(limit)") { load() }
    }

    private func day(_ date: JournalDate, pageID: String, focus: Bool) -> some View {
        let live = focus || onScreen.contains(pageID) || editing.contains(pageID)
        return ZStack(alignment: .topLeading) {
            if live {
                dayContent(date, pageID: pageID, focus: focus)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[pageID] = $0 }
            } else {
                Color.clear.frame(height: heights[pageID] ?? 140)
            }
        }
        .onScrollVisibilityChange(threshold: 0.001) { visible in
            if visible { onScreen.insert(pageID) } else { onScreen.remove(pageID) }
        }
    }

    /// A day is a card: its title over its blocks.
    private func dayContent(_ date: JournalDate, pageID: String, focus: Bool) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Button { try? store.graph.ensureJournal(date, author: .me); store.databaseChanged(); store.open(.page(pageID)) } label: {
                Text(date.longTitle).pageTitleFont(store.theme).foregroundStyle(ThemeColor.text)
                    .multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
            if focus || editing.contains(pageID) {
                PageEditor(store: store, pageID: pageID, journal: date, autofocus: (focus && !UserDefaults.standard.bool(forKey: "perf.noAutofocus")) || editing.contains(pageID),
                           overhang: Space.xl * 2).id(pageID)
            } else {
                JournalDayText(store: store, pageID: pageID) { editing.insert(pageID) }
            }
        }
        .readingCard(compact: store.compact)
    }

    private func load() {
        let pages = (try? store.graph.journals(before: nil, limit: limit)) ?? []
        days = pages
        canLoadMore = pages.count >= limit
    }

    /// Splits journal pages (newest first) into the days after `today` and the days before it, dropping today itself.
    static func split(_ pages: [Page], around today: JournalDate) -> (later: [(page: Page, date: JournalDate)], earlier: [(page: Page, date: JournalDate)]) {
        let dated = pages.compactMap { page in page.journalDate.flatMap(JournalDate.init(iso:)).map { (page: page, date: $0) } }
        return (dated.filter { $0.date > today }, dated.filter { $0.date < today })
    }
}

/// A day's blocks as read-only text with bullets and indentation, laid out like the editor (so a day doesn't move when it turns
/// into one): rows `blockGap` apart, children `indent` in with a rail under their parent's bullet. On the Mac the row under the
/// pointer takes the hover highlight. Tapping it turns the day into an editor.
struct JournalDayText: View {
    let store: GraphStore
    let pageID: String
    let edit: () -> Void
    @State private var rows: [(row: OutlineRow, hidden: Bool)] = []
    @State private var hovered: Int?

    /// The editor's bullet column (`OutlineMetrics.gutter`).
    private static let gutter: CGFloat = 20
    /// A row's padding above and below its text: the highlight's `Space.xs`, and `Space.xxs` more for the editor's taller lines
    /// (its line height multiple), so the rows sit where the editor's do.
    private static let rowPadding = Space.xs + Space.xxs

    var body: some View {
        let spacing = store.theme.spacing
        let gap = CGFloat(spacing.blockGap) - Space.xs * 2 - Space.xxs * 2
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, item in
                if !item.hidden {
                    let depth = item.row.depth
                    HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                        BlockMarker(text: item.row.text)
                            .frame(width: Self.gutter)
                        VStack(alignment: .leading, spacing: Space.s) {
                            RenderedBlockText(text: item.row.text, store: store, selectable: false)
                            if let info = VoiceNote.info(in: item.row.text) {
                                VoiceNotePlayer(store: store, blockID: item.row.blockID, info: info)
                            }
                        }
                    }
                    .padding(.vertical, Self.rowPadding).padding(.horizontal, Space.s)
                    .editHighlight(isEditing: false, isHovered: hovered == i)
                    .onHover { inside in
                        if inside { hovered = i } else if hovered == i { hovered = nil }
                    }
                    .padding(.leading, CGFloat(depth) * CGFloat(spacing.indent))
                    .padding(.vertical, gap / 2)
                    .background(alignment: .topLeading) { rails(depth: depth, indent: CGFloat(spacing.indent), gap: gap) }
                }
            }
        }
        .padding(.vertical, CGFloat(6) - Self.rowPadding - gap / 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture(perform: edit)
        .task(id: store.revision) {
            let doc = OutlineDoc(tree: (try? store.graph.tree(pageID: pageID)) ?? [])
            let hidden = doc.hiddenFlags()
            rows = doc.rows.enumerated().map { ($0.element, hidden.indices.contains($0.offset) ? hidden[$0.offset] : false) }
        }
    }

    /// The rails under each ancestor's bullet, from just under the row above to the bottom of this row's text.
    private func rails(depth: Int, indent: CGFloat, gap: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<depth, id: \.self) { level in
                Rectangle().fill(ThemeColor.line).frame(width: 1)
                    .padding(.bottom, gap / 2 + Self.rowPadding)
                    .offset(x: CGFloat(level) * indent + Space.s + Self.gutter / 2)
            }
        }
        .accessibilityHidden(true)
    }
}

extension View {
    /// The reading column of the journal and page screens: at most 780 pt wide, centred, with the screen's gutters around it.
    func readingColumn(compact: Bool) -> some View {
        frame(maxWidth: 780, alignment: .leading)
            .padding(.horizontal, compact ? Space.l : Space.xl)
            .padding(.vertical, compact ? Space.l : Space.xxl)
            .frame(maxWidth: .infinity)
            .padding(.bottom, Space.xxl)
    }

    /// A journal day or a page body: a roomy card on a wide screen, a regular one on the phone.
    @ViewBuilder func readingCard(compact: Bool) -> some View {
        if compact { cardSurface(.regular) } else { cardSurface(.roomy) }
    }
}
