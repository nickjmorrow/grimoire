import GrimoireCore
import SharedUI
import SwiftUI

/// Linked and unlinked references under a page.
struct ReferencesView: View {
    let store: GraphStore
    let pageID: String
    @State private var linked: [Reference] = []
    @State private var unlinked: [Reference] = []
    @State private var showUnlinked = false

    var body: some View {
        if !linked.isEmpty || !unlinked.isEmpty {
            VStack(alignment: .leading, spacing: Space.m) {
                Divider().overlay(ThemeColor.line).padding(.bottom, Space.s)
                if !linked.isEmpty {
                    header(SectionLabel("Linked references", count: linked.reduce(0) { $0 + $1.blocks.count }), symbol: "link")
                    groupsView(linked)
                }
                if !unlinked.isEmpty {
                    Button { showUnlinked.toggle() } label: {
                        header(SectionLabel("Unlinked references", count: unlinked.reduce(0) { $0 + $1.blocks.count }),
                               symbol: showUnlinked ? "chevron.down" : "chevron.right")
                    }.buttonStyle(.plain)
                    if showUnlinked { groupsView(unlinked) }
                }
            }
            .padding(.top, Space.l)
            .task(id: "\(pageID)-\(store.revision)") { load() }
        } else {
            Color.clear.frame(height: 0).task(id: "\(pageID)-\(store.revision)") { load() }
        }
    }

    private func header(_ label: SectionLabel, symbol: String) -> some View {
        HStack(spacing: Space.s) {
            Image(systemName: symbol).appText(.glyph, weight: .bold).foregroundStyle(ThemeColor.dim).accessibilityHidden(true)
            label
        }
    }

    /// Each page the references come from is a card: its title (a calendar for a journal day) over the blocks.
    private func groupsView(_ groups: [Reference]) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            ForEach(groups, id: \.page.id) { g in
                VStack(alignment: .leading, spacing: Space.s) {
                    Button { store.open(.page(g.page.id)) } label: {
                        HStack(spacing: Space.s) {
                            Image(systemName: g.page.kind == .journal ? "calendar" : "doc").accessibilityHidden(true)
                            Text(title(of: g.page))
                        }
                        .appText(.row, weight: .semibold).foregroundStyle(ThemeColor.dim)
                    }.buttonStyle(.plain)
                    ForEach(g.blocks, id: \.id) { b in ReferenceRow(store: store, text: b.text) { store.open(.page(g.page.id), newPane: NSEventModifier.shiftHeld) } }
                }
                .cardSurface()
            }
        }
    }

    private func title(of p: Page) -> String {
        p.kind == .journal ? (p.journalDate.flatMap(JournalDate.init(iso:))?.longTitle ?? p.title) : p.title
    }

    private func load() {
        linked = (try? store.graph.backlinks(pageID: pageID)) ?? []
        unlinked = (try? store.graph.unlinkedReferences(pageID: pageID)) ?? []
    }
}

/// One referencing block: a bullet and its text, on the hover highlight; clicking opens the page it's on.
private struct ReferenceRow: View {
    let store: GraphStore
    let text: String
    let open: () -> Void
    @State private var hovered = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            BlockMarker(text: text)
            RenderedBlockText(text: text, store: store)
        }
        .padding(.vertical, Space.xs).padding(.horizontal, Space.s)
        .editHighlight(isEditing: false, isHovered: hovered)
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture(perform: open)
    }
}

enum NSEventModifier {
    static var shiftHeld: Bool {
        #if canImport(AppKit)
        return NSEvent.modifierFlags.contains(.shift)
        #else
        return false
        #endif
    }
}
