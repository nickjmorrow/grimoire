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
            Color.black.opacity(0.28).ignoresSafeArea()
                .onTapGesture { store.paletteVisible = false }
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: store.paletteMode == .search ? "text.magnifyingglass" : store.paletteMode == .commands ? "command" : "magnifyingglass").foregroundStyle(ThemeColor.faint)
                    TextField(placeholder, text: $query)
                        .textFieldStyle(.plain).appText(.input).foregroundStyle(ThemeColor.text)
                        #if os(iOS)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.go)
                        #endif
                        .focused($focused)
                        .onSubmit { run(newPane: false) }
                        .accessibilityIdentifier("palette-field")
                }
                .padding(.horizontal, Space.l).frame(minHeight: 50)
                Divider().overlay(ThemeColor.line)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: Space.xxs) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                                row(item, selected: i == selection)
                                    .id(item.id)
                                    .onTapGesture { selection = i; run(newPane: NSEventModifierCheck.commandHeld) }
                            }
                            if items.isEmpty { Text("No matches").foregroundStyle(ThemeColor.dim).padding(20) }
                        }.padding(6)
                    }
                    .frame(height: min(store.compact ? 396 : 380, CGFloat(max(items.count, 1)) * 34 + 12))
                    .onChange(of: selection) { _, new in if items.indices.contains(new) { proxy.scrollTo(items[new].id) } }
                }
            }
            .frame(maxWidth: 580)
            .padding(.horizontal, Space.m)
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(ThemeColor.field))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).stroke(ThemeColor.line, lineWidth: 1))
            .shadow(color: ThemeOverlay.shadowColor, radius: 24, y: 10)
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

    private func refresh() { items = Palette.items(query: query, store: store, mode: store.paletteMode) }
    private func move(_ d: Int) { guard !items.isEmpty else { return }; selection = (selection + d + items.count) % items.count }

    private func run(newPane: Bool) {
        guard items.indices.contains(selection) else { return }
        let item = items[selection]
        store.paletteVisible = false
        item.run(store, newPane)
    }

    private func row(_ item: PaletteItem, selected: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.symbol).frame(width: 18).foregroundStyle(selected ? ThemeColor.accent : ThemeColor.faint)
            Text(item.title).lineLimit(1).appText(.item).foregroundStyle(ThemeColor.text)
            if let s = item.subtitle { Text(s).appText(.note).foregroundStyle(ThemeColor.faint).lineLimit(1) }
            Spacer(minLength: 8)
            if !store.compact, let k = item.shortcut { Text(k).appText(.note, design: .rounded).foregroundStyle(ThemeColor.dim) }
        }
        .padding(.horizontal, 10).frame(minHeight: 32)
        .background(RoundedRectangle(cornerRadius: Radius.small, style: .continuous).fill(selected ? store.selectionFill : .clear))
        .contentShape(Rectangle())
    }
}

#if canImport(AppKit)
import AppKit

enum NSEventModifierCheck { static var commandHeld: Bool { NSEvent.modifierFlags.contains(.command) } }
#else
enum NSEventModifierCheck { static var commandHeld: Bool { false } }
#endif
