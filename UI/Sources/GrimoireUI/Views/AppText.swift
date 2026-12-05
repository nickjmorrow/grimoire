import SwiftUI

/// The type of Grimoire's own chrome: the sidebar, the pane bar, lists and dialogs. It is set tighter than SharedUI's text roles
/// and at the same size on Mac and iPhone, so each kind names the system text style that has that size on each platform.
/// Being text styles, they grow with the reader's text size. The outline's own type comes from the theme (`Theme.Fonts`).
enum AppText {
    case glyph         // the smallest marks: a disclosure chevron
    case meta          // dates, counts, field labels (11 pt)
    case badge         // the sync badge's words
    case note          // explanations and status lines (12 pt)
    case barTitle      // the pane bar's title
    case row           // list and menu rows (13 pt)
    case item          // the command palette's rows
    case input         // the command palette's field
    case heading       // a dialog's title (17 pt)
    case question      // a flashcard's front (22 pt)
    case sidebarRow    // a touch-sized row on iPhone, a compact one on the Mac
    case sidebarIcon

    var style: Font.TextStyle {
        #if os(iOS)
        switch self {
        case .glyph, .meta, .badge: .caption2
        case .note: .caption
        case .barTitle, .row, .sidebarIcon: .footnote
        case .item, .sidebarRow: .subheadline
        case .input: .callout
        case .heading: .body
        case .question: .title2
        }
        #else
        switch self {
        case .glyph: .caption2
        case .meta, .badge, .sidebarIcon: .subheadline
        case .note: .callout
        case .barTitle, .row, .item, .sidebarRow: .body
        case .input: .title3
        case .heading: .title2
        case .question: .title
        }
        #endif
    }
}

extension View {
    /// Sets the font for a kind of chrome text. Color is separate: `.foregroundStyle(ThemeColor.dim)`.
    func appText(_ text: AppText, weight: Font.Weight = .regular, design: Font.Design = .default) -> some View {
        font(.system(text.style, design: design, weight: weight))
    }
}
