import GrimoireCore
import SharedUI
import SwiftUI

/// Under a page's title: how many flashcards the page holds and a way to review them, all at once or one chapter (bullet) at a time.
struct CardsBar: View {
    let store: GraphStore
    let pageID: String
    @State private var showGroups = false
    @State private var groups: [CardGroup] = []
    /// Read when the page or the data changes, not on every redraw.
    @State private var counts = CardCounts(due: 0, new: 0, total: 0)

    var body: some View {
        content.task(id: "\(pageID)-\(store.revision)") {
            counts = (try? store.graph.cardCounts(scope: .page(pageID))) ?? CardCounts(due: 0, new: 0, total: 0)
        }
    }

    @ViewBuilder private var content: some View {
        if counts.total > 0 {
            VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Button {
                    groups = (try? store.graph.cardGroups(pageID: pageID)) ?? []
                    if groups.isEmpty { review(nil) } else { showGroups.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "rectangle.stack").appText(.meta)
                        Text(Self.summary(counts)).appText(.note, weight: .medium)
                    }
                    .padding(.horizontal, 10).frame(minHeight: 24)
                    .background(Capsule().fill(ThemeColor.field))
                    .foregroundStyle(counts.due + counts.new > 0 ? ThemeColor.info : ThemeColor.dim)
                }
                .buttonStyle(.pressable)
                .help("Review this page's flashcards")
                Spacer()
            }
            if showGroups { picker(counts) }
            }
            .padding(.horizontal, CGFloat(store.theme.spacing.pagePadding) + 4).padding(.bottom, Space.s)
        }
    }

    static func summary(_ c: CardCounts) -> String {
        let cards = "\(c.total) card\(c.total == 1 ? "" : "s")"
        if c.due + c.new == 0 { return DisplayFormat.summary([cards, "all caught up"]) }
        return DisplayFormat.summary([cards, [c.due > 0 ? "\(c.due) due" : nil, c.new > 0 ? "\(c.new) new" : nil].compactMap { $0 }.joined(separator: ", ")])
    }

    private func picker(_ all: CardCounts) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xxs) {
                row("Whole page", all, depth: 0, bold: true) { review(nil) }
                Divider().overlay(ThemeColor.line).padding(.vertical, Space.xs)
                ForEach(groups) { g in row(Self.cleaned(g.title), g.counts, depth: g.depth, bold: false) { review(g.blockID) } }
            }
            .padding(Space.s)
        }
        .frame(maxWidth: 420, maxHeight: 360)
        .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(ThemeColor.field))
        .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).stroke(ThemeColor.line))
    }

    private func row(_ title: String, _ c: CardCounts, depth: Int, bold: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.s) {
                Text(title).appText(.row, weight: bold ? .semibold : .regular).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 8)
                Text(c.due + c.new > 0 ? "\(c.due + c.new) to do" : "\(c.total)").appText(.meta)
                    .foregroundStyle(c.due + c.new > 0 ? ThemeColor.info : ThemeColor.faint)
            }
            .padding(.leading, CGFloat(depth) * 14 + 6).padding(.trailing, 6).frame(minHeight: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func review(_ block: String?) {
        showGroups = false
        store.open(.review(page: pageID, block: block))
    }

    /// A bullet's first line without link brackets, for a one-line label.
    static func cleaned(_ text: String) -> String {
        let line = text.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? text
        return line.replacingOccurrences(of: "[[", with: "").replacingOccurrences(of: "]]", with: "").trimmingCharacters(in: .whitespaces)
    }
}
