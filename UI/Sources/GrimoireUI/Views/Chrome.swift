import GrimoireCore
import SharedUI
import SwiftUI

/// The colors of Grimoire's theme that SharedUI's roles don't cover.
extension ThemeExtra {
    static let tag = ThemeExtra("tag")
    static let bullet = ThemeExtra("bullet")
}

extension View {
    /// A page or journal day's title: SharedUI's title face (the Grimoire theme's) at the theme's title size, growing with the
    /// reader's text size; a theme file that names its own font family keeps it.
    @ViewBuilder func pageTitleFont(_ theme: Theme) -> some View {
        if theme.fonts.family != nil {
            font(Font(theme.titleFont()))
        } else {
            // `bold: false` is the face's regular slot, which for Grimoire is Plus Jakarta Sans SemiBold, as drawn.
            titleFace(size: CGFloat(theme.fonts.titleSize), relativeTo: .title, bold: false)
        }
    }

    /// macOS 26+ draws a soft blurred "scroll edge effect" (live backdrop filters) at the edges of every scroll view. It costs the window server
    /// more the bigger the window gets, and the app's flat panes don't need it.
    @ViewBuilder func calmScroll() -> some View {
        if #available(macOS 26, iOS 26, *) { scrollEdgeEffectHidden(true, for: .all) } else { self }
    }
}

/// A small circular toolbar button.
struct IconButton: View {
    let symbol: String
    /// What the button does, for VoiceOver and the hover tip: the glyph alone says nothing to someone who can't see it.
    let label: String
    let store: GraphStore
    var enabled = true
    let action: () -> Void
    @State private var hover = false
    /// The tappable square: a fingertip needs more than the 24 pt glyph circle.
    private static var touch: CGFloat {
        #if os(iOS)
        40
        #else
        24
        #endif
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .appText(.note, weight: .semibold)
                .frame(width: 24, height: 24)
                .foregroundStyle(enabled ? ThemeColor.dim : ThemeColor.faint).opacity(enabled ? 1 : 0.5)
                .background { if hover && enabled { Circle().fill(ThemeColor.field) } }
                .frame(width: Self.touch, height: Self.touch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
        .disabled(!enabled)
        .onHover { hover = $0 }
    }
}

/// Block text rendered read-only with the same styling as the editor (used in reference lists and search results).
struct RenderedBlockText: View {
    let text: String
    let store: GraphStore
    /// Selectable text is a heavier view on macOS; screens that show many blocks turn it off.
    var selectable = true
    var body: some View {
        if selectable {
            rendered.lineSpacing(2).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
        } else {
            rendered.lineSpacing(2).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The block as the editor shows it outside editing: syntax concealed, page links, tags and properties drawn as chips.
    private var rendered: some View {
        let storage = styled
        var parts: [Text] = []
        storage.enumerateAttribute(InlineChips.key, in: NSRange(location: 0, length: storage.length)) { value, r, _ in
            let part = Text(Self.attributed(storage.attributedSubstring(from: r)))
            parts.append((value as? InlineChip).map { part.customAttribute(InlineChipAttribute(chip: $0)) } ?? part)
        }
        let out = parts.reduce(Text(verbatim: ""), +)
        return out.textRenderer(InlineChipRenderer())
    }

    private var styled: NSAttributedString {
        let theme = store.theme
        let storage = NSMutableAttributedString(string: OutlineStorage.storageText(store.expandBlockRefs(text)) + "\n", attributes: ParagraphStyler.baseAttributes(theme: theme))
        ParagraphStyler.apply(to: storage, range: NSRange(location: 0, length: storage.length), theme: theme, concealSyntax: true)
        storage.deleteCharacters(in: NSRange(location: storage.length - 1, length: 1))
        storage.removeAttribute(.paragraphStyle, range: NSRange(location: 0, length: storage.length))
        return storage
    }

    private static func attributed(_ s: NSAttributedString) -> AttributedString {
        #if canImport(AppKit)
        return (try? AttributedString(s, including: \.appKit)) ?? AttributedString(s.string)
        #else
        return (try? AttributedString(s, including: \.uiKit)) ?? AttributedString(s.string)
        #endif
    }
}

/// A read-only row's marker, as the editor draws it in its gutter: a bullet, or a task's checkbox (the keyword itself is
/// concealed in the text).
struct BlockMarker: View {
    let text: String
    var body: some View {
        if text.hasPrefix("DONE ") {
            RoundedRectangle(cornerRadius: Radius.xs).fill(ThemeColor.done)
                .overlay {
                    // The editor's check, drawn the same way.
                    Path { p in
                        p.move(to: CGPoint(x: 3, y: 7)); p.addLine(to: CGPoint(x: 5.5, y: 9.6)); p.addLine(to: CGPoint(x: 11, y: 4.4))
                    }
                    .stroke(ThemeColor.background, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                }
                .frame(width: 14, height: 14).offset(y: 2).accessibilityLabel("Done")
        } else if text.hasPrefix("TODO ") || text.hasPrefix("DOING ") {
            RoundedRectangle(cornerRadius: Radius.xs)
                .strokeBorder(text.hasPrefix("DOING ") ? ThemeColor.accent : ThemeColor.dim, lineWidth: 1.5)
                .frame(width: 14, height: 14).offset(y: 2).accessibilityLabel(text.hasPrefix("DOING ") ? "Doing" : "To do")
        } else {
            Circle().fill(ThemeExtra.bullet).frame(width: 6, height: 6).offset(y: -1).accessibilityHidden(true)
        }
    }
}

extension JournalDate {
    /// "Monday, October 5, 2026"
    var longTitle: String { title(format: "EEEE, MMMM d, yyyy") }
}
