import GrimoireCore
import SharedUI
import SwiftUI

/// One page's outline editor: the platform text view, with SharedUI's `.editHighlight` drawn behind it around the block being
/// edited and (on the Mac) the block under the pointer. The text view is transparent and reports where those blocks are.
public struct PageEditor: View {
    let store: GraphStore
    let pageID: String
    var journal: JournalDate?
    var autofocus = false
    /// How much of the editor's room under its last block may hang past its layout bounds (see `BlockHighlights.roomBelow`):
    /// no more than what's empty below it, or the editor would take clicks meant for the view underneath.
    var overhang: CGFloat = 0
    @State private var highlights = BlockHighlights()

    public init(store: GraphStore, pageID: String, journal: JournalDate? = nil, autofocus: Bool = false, overhang: CGFloat = 0) {
        self.store = store; self.pageID = pageID; self.journal = journal; self.autofocus = autofocus; self.overhang = overhang
    }

    public var body: some View {
        PageEditorHost(store: store, pageID: pageID, journal: journal, autofocus: autofocus, highlights: $highlights)
            .background(alignment: .topLeading) { BlockHighlightLayer(highlights: highlights) }
            .overlay(alignment: .topLeading) { VoiceNoteLayer(store: store, slots: highlights.voiceNotes) }
            // The empty line under the last block (and the Mac's click strip) hangs into the room below (a card's bottom padding),
            // so the card ends nearer the last row, as drawn; a click there still lands in the editor.
            .padding(.bottom, -min(highlights.roomBelow, overhang))
    }
}

/// The highlights as SwiftUI shapes at the rectangles the text view reported.
struct BlockHighlightLayer: View {
    let highlights: BlockHighlights

    var body: some View {
        ZStack(alignment: .topLeading) {
            // The highlight goes on the box before it moves: `.offset` moves the drawing, not the frame later modifiers use.
            if let r = highlights.hovered { box(r).editHighlight(isEditing: false, isHovered: true).offset(x: r.minX, y: r.minY) }
            if let r = highlights.editing { box(r).editHighlight(isEditing: true).offset(x: r.minX, y: r.minY) }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func box(_ r: CGRect) -> some View { Color.clear.frame(width: r.width, height: r.height) }
}

extension Binding where Value == BlockHighlights {
    /// The text view reports from inside AppKit/UIKit callbacks, some of them during a SwiftUI layout pass: set the state after it.
    func deferredSetter() -> (BlockHighlights) -> Void {
        { value in DispatchQueue.main.async { if wrappedValue != value { wrappedValue = value } } }
    }
}

#if os(macOS)
import AppKit

/// SwiftUI host for one page's text view. Pages stack inside an outer scroll view, so the view reports its full height.
struct PageEditorHost: NSViewRepresentable {
    let store: GraphStore
    let pageID: String
    var journal: JournalDate?
    var autofocus = false
    @Binding var highlights: BlockHighlights

    func makeNSView(context _: Context) -> OutlineTextView {
        let view = OutlineTextView(theme: store.theme)
        let model = PageEditorModel(graph: store.graph, pageID: pageID)
        if let journal { let graph = store.graph; model.prepare = { try graph.ensureJournal(journal, author: .me) } }
        view.model = model
        let failureStore = store
        model.onSaveFailed = { [weak failureStore] error in failureStore?.show("Couldn't save: \(error)") }
        var doc = (try? model.load()) ?? OutlineDoc(rows: [])
        if doc.rows.isEmpty { doc = OutlineDoc(rows: [OutlineRow(blockID: nil, depth: 0, text: "")]) }
        view.load(doc)
        view.autofocus = autofocus
        store.register(model)
        model.onSaved = { [weak store] in store?.refreshPending(); store?.kickSync() }
        let store = store
        view.autocompleteSource = store.autocompleteSource
        let pageID = pageID
        view.onCaretBlockChange = { [weak store] id in store?.caretBlock = id.map { GraphStore.CaretBlock(pageID: pageID, blockID: $0) } }
        view.onOpenLink = { target, newPane in store.openLink(target, newPane: newPane) }
        view.onContentSizeChange = { [weak view] in view?.invalidateIntrinsicContentSize() }
        view.onHighlightChange = $highlights.deferredSetter()
        return view
    }

    func updateNSView(_ view: OutlineTextView, context _: Context) {
        if view.theme != store.theme { view.applyTheme(store.theme) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: OutlineTextView, context _: Context) -> CGSize? {
        let w = proposal.width ?? 600
        let width = (w.isFinite && w > 0) ? w : 600
        return CGSize(width: width, height: nsView.contentHeight(forWidth: width))
    }

    static func dismantleNSView(_ view: OutlineTextView, coordinator _: ()) { view.flushPendingSave() }
}
#endif
