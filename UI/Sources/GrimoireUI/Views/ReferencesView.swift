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
        VStack(alignment: .leading, spacing: 14) {
            if !linked.isEmpty {
                section("Linked references", count: linked.reduce(0) { $0 + $1.blocks.count }, groups: linked)
            }
            if !unlinked.isEmpty {
                Button { showUnlinked.toggle() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: showUnlinked ? "chevron.down" : "chevron.right").appText(.glyph, weight: .bold)
                        Text("Unlinked references").appText(.meta, weight: .semibold).tracking(0.6)
                        Text("\(unlinked.reduce(0) { $0 + $1.blocks.count })").appText(.meta).foregroundStyle(ThemeColor.faint)
                    }.foregroundStyle(ThemeColor.dim)
                }.buttonStyle(.plain)
                if showUnlinked { groupsView(unlinked) }
            }
        }
        .padding(.horizontal, CGFloat(store.theme.spacing.pagePadding) + 4).padding(.top, 36)
        .task(id: "\(pageID)-\(store.revision)") { load() }
    }

    private func section(_ title: String, count: Int, groups: [Reference]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title, count: count)
            groupsView(groups)
        }
    }

    private func groupsView(_ groups: [Reference]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(groups, id: \.page.id) { g in
                VStack(alignment: .leading, spacing: 6) {
                    Button { store.open(.page(g.page.id)) } label: {
                        Text(title(of: g.page)).appText(.row, weight: .semibold).foregroundStyle(ThemeColor.info)
                    }.buttonStyle(.plain)
                    ForEach(g.blocks, id: \.id) { b in
                        HStack(alignment: .top, spacing: Space.s) {
                            Circle().fill(ThemeExtra.bullet).frame(width: 5, height: 5).padding(.top, Space.s)
                            RenderedBlockText(text: b.text, store: store)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { store.open(.page(g.page.id), newPane: NSEventModifier.shiftHeld) }
                    }
                }
                .padding(Space.m)
                .background(RoundedRectangle(cornerRadius: CGFloat(store.theme.radius), style: .continuous).fill(ThemeColor.bar))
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

enum NSEventModifier {
    static var shiftHeld: Bool {
        #if canImport(AppKit)
        return NSEvent.modifierFlags.contains(.shift)
        #else
        return false
        #endif
    }
}
