import GrimoireCore
import SharedUI
import SwiftUI

struct Sidebar: View {
    let store: GraphStore

    var body: some View {
        // A plain stack, not safeAreaInset: on macOS 26+ an inset over a scroll view adds a live-blur "scroll pocket" behind it.
        VStack(spacing: 0) {
            list
            footer
        }
        .background(ThemeColor.bar)
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: Space.s) {
                    Image(systemName: "square.grid.3x3.fill").appText(.sidebarIcon).foregroundStyle(ThemeColor.dim).accessibilityHidden(true)
                    Text("Grimoire").appText(.heading, weight: .semibold).foregroundStyle(ThemeColor.text)
                }
                .padding(.horizontal, Space.m).padding(.top, Space.m).padding(.bottom, Space.s)
                searchField
                    .padding(.bottom, Space.s)
                row("Journals", "calendar", .journals)
                row("All pages", "doc.text", .allPages)
                row("Tags", "tag", .tags)
                row(store.dueCards > 0 ? "Review (\(store.dueCards))" : "Review", "rectangle.stack", .review(page: nil, block: nil))
                if !store.favorites.isEmpty {
                    header("Favorites")
                    ForEach(store.favorites, id: \.id) { pageRow($0, icon: "star") }
                }
                header("Recent")
                ForEach(store.recents, id: \.id) { pageRow($0, icon: "doc") }
            }
            .padding(.horizontal, Space.m).padding(.bottom, Space.l)
        }
        .calmScroll()
    }

    @ViewBuilder private var footer: some View {
        if store.syncStatus != .off {
            Button(action: tapSync) {
                HStack(spacing: 6) {
                    Circle().frame(width: 6, height: 6).foregroundStyle(syncColor).accessibilityHidden(true)
                    Text(store.syncStatus.label).appText(.meta).foregroundStyle(ThemeColor.faint)
                    Spacer()
                }
                .padding(.horizontal, 14).padding(.vertical, Space.s)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func tapSync() {
        if case .failed = store.syncStatus, !store.syncIssues.isEmpty { store.showSyncIssues(); return }
        if let e = store.lastSyncError { store.show("Sync: \(e)") }
        store.syncNow()
    }

    private var syncColor: ThemeColor {
        switch store.syncStatus {
        case .synced: return ThemeColor.done
        case .syncing: return ThemeColor.accent
        case .offline: return ThemeColor.warning
        case .failed: return ThemeColor.danger
        case .off: return ThemeColor.background
        }
    }

    private func header(_ title: String) -> some View {
        SectionLabel(title)
            .padding(.horizontal, Space.m).padding(.top, Space.l).padding(.bottom, Space.xs)
    }

    /// Opens the palette, which searches pages and blocks: a field-colored box like a search field.
    private var searchField: some View {
        Button { store.showPalette(.all) } label: {
            HStack(spacing: Space.s) {
                Image(systemName: "magnifyingglass").appText(.sidebarIcon).accessibilityHidden(true)
                Text("Search").appText(.sidebarRow)
                Spacer(minLength: 0)
            }
            .foregroundStyle(ThemeColor.dim)
            .padding(.horizontal, Space.m).padding(.vertical, Space.s)
            .background(ThemeColor.field, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Search")
    }

    private func row(_ title: String, _ symbol: String, _ location: Location) -> some View {
        SidebarRow(store: store, title: title, symbol: symbol, active: store.focusedPane.location == location) { store.open(location) }
    }

    private func pageRow(_ page: Page, icon: String?) -> some View {
        SidebarRow(store: store, title: page.kind == .journal ? (page.journalDate.flatMap(JournalDate.init(iso:))?.longTitle ?? page.title) : page.title,
                   symbol: icon, active: store.focusedPane.location == .page(page.id)) { store.open(.page(page.id)) }
            .contextMenu {
                Button("Open in New Pane") { store.open(.page(page.id), newPane: true) }
                Button("Delete Page…", role: .destructive) { store.requestDeletePage(page.id) }
            }
    }
}

struct SidebarRow: View {
    let store: GraphStore
    let title: String
    var symbol: String?
    var active: Bool
    let action: () -> Void
    @State private var hover = false
    /// The icon column grows with the reader's text size, so a larger glyph doesn't run into the title.
    @ScaledMetric(relativeTo: .footnote) private var iconWidth = SidebarRow.touchScale * 16
    /// On iPhone the sidebar is a touch list: bigger type and ~44 pt rows. The Mac keeps its compact rows.
    private static var touchScale: CGFloat {
        #if os(iOS)
        1.2
        #else
        1
        #endif
    }
    private static var verticalPadding: CGFloat {
        #if os(iOS)
        11
        #else
        Space.s - 1
        #endif
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s) {
                if let symbol {
                    Image(systemName: symbol).appText(.sidebarIcon).frame(width: iconWidth)
                }
                Text(title).appText(.sidebarRow, weight: active ? .semibold : .medium).lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(active || hover ? ThemeColor.text : ThemeColor.dim)
            .padding(.horizontal, Space.m).padding(.vertical, Self.verticalPadding)
            .background {
                // Selected on the raised fill, hovered on the field color.
                if active || hover {
                    RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(active ? ThemeColor.raised : ThemeColor.field)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
