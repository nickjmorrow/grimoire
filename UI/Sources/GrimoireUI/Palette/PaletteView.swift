import GrimoireCore
import SharedUI
import SwiftUI

/// The ⌘K overlay: one text field, one ranked list. ↑/↓ move, ↩ runs, ⌘↩ runs in a new pane, esc closes, `>` limits to commands.
struct PaletteView: View {
    let store: GraphStore
    @State private var query = ""
    @State private var selection = 0
    @State private var items: [PaletteItem] = []
    @FocusState private var focused: Bool

    var body: some View {
        ZStack(alignment: .top) {
            ThemeOverlay.scrim.view.ignoresSafeArea()
                .onTapGesture { store.paletteVisible = false }
            VStack(spacing: 0) {
                HStack(spacing: Space.m) {
                    Image(systemName: store.paletteMode == .search ? "text.magnifyingglass" : store.paletteMode == .commands ? "command" : "magnifyingglass").foregroundStyle(ThemeColor.dim)
                    TextField(placeholder, text: $query)
                        .textFieldStyle(.plain).appText(.input).foregroundStyle(ThemeColor.text)
                        #if os(iOS)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.go)
                        #endif
                        .focused($focused)
                        .onSubmit { run(newPane: false) }
                        .accessibilityIdentifier("palette-field")
                    if !store.compact { Chip("esc").outlined().accessibilityHidden(true) }
                }
                .padding(.horizontal, Space.l).frame(minHeight: 52)
                Divider().overlay(ThemeColor.line)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: Space.xxs) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                                row(item, selected: i == selection)
                                    .id(item.id)
                                    .onTapGesture { selection = i; run(newPane: NSEventModifierCheck.commandHeld) }
                            }
                            if items.isEmpty { Text("No matches").foregroundStyle(ThemeColor.dim).padding(Space.l) }
                        }.padding(Space.s)
                    }
                    .frame(height: min(store.compact ? 396 : 380, CGFloat(max(items.count, 1)) * 36 + Space.s * 2))
                    .onChange(of: selection) { _, new in if items.indices.contains(new) { proxy.scrollTo(items[new].id) } }
                }
            }
            .cardSurface(.rows)
            .compositingGroup()                     // one shadow for the panel, not one under each row's text
            .shadow(color: ThemeOverlay.shadowColor, radius: 24, y: 12)
            .frame(maxWidth: 580)
            .padding(.horizontal, Space.m)
            .padding(.top, store.compact ? 8 : 90)
        }
        .onAppear { query = ""; refresh(); focused = true }
        .onChange(of: query) { _, _ in selection = 0; refresh() }
        .onChange(of: store.paletteMode) { _, _ in refresh() }
        .onKeyPress(.downArrow) { move(1); return .handled }
        .onKeyPress(.upArrow) { move(-1); return .handled }
        .onKeyPress(.escape) { store.paletteVisible = false; return .handled }
        .onKeyPress(.return, phases: .down) { press in
            if press.modifiers.contains(.command) { run(newPane: true); return .handled }
            return .ignored
        }
    }

    private var placeholder: String {
        switch store.paletteMode {
        case .search: return "Search everything…"
        case .commands: return "Run a command…"
        case .all: return store.compact ? "Search or run a command…" : "Go to a page, search, or run a command…  (> for commands)"
        }
    }

    private func refresh() {
        items = Palette.items(query: query, store: store, mode: store.paletteMode)
        store.paletteListedQuery = query
    }
    private func move(_ d: Int) { guard !items.isEmpty else { return }; selection = (selection + d + items.count) % items.count }

    private func run(newPane: Bool) {
        guard items.indices.contains(selection) else { return }
        let item = items[selection]
        store.paletteVisible = false
        item.run(store, newPane)
    }

    /// A row: its symbol and title, then what kind of thing it is ("Favorite", "Journal") or its shortcut as a quiet chip; the
    /// selected row sits on the raised fill and says Return runs it.
    private func row(_ item: PaletteItem, selected: Bool) -> some View {
        HStack(spacing: Space.s) {
            Image(systemName: item.symbol).frame(width: 18).foregroundStyle(selected ? ThemeColor.text : ThemeColor.faint).accessibilityHidden(true)
            Text(item.title).lineLimit(1).appText(.item, weight: selected ? .semibold : .regular)
                .foregroundStyle(selected ? ThemeColor.text : ThemeColor.dim)
            Spacer(minLength: Space.s)
            if selected, !store.compact {
                Text("Return ↵").appText(.meta, weight: .semibold, design: .monospaced).foregroundStyle(ThemeColor.accent)
            } else if let s = item.subtitle, item.kind == .block {
                Text(s).appText(.note).foregroundStyle(ThemeColor.faint).lineLimit(1)
            } else if let s = item.subtitle {
                Chip(s).outlined()
            } else if !store.compact, let k = item.shortcut {
                Chip(k).outlined()
            }
        }
        .padding(.horizontal, Space.m).frame(minHeight: 34)
        .background { if selected { RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(ThemeColor.raised) } }
        .contentShape(Rectangle())
    }
}

#if canImport(AppKit)
import AppKit

enum NSEventModifierCheck { static var commandHeld: Bool { NSEvent.modifierFlags.contains(.command) } }
#else
enum NSEventModifierCheck { static var commandHeld: Bool { false } }
#endif
