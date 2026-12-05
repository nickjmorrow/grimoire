#if os(iOS)
import GrimoireCore
import SwiftUI
import UIKit

/// SwiftUI host for one page's text view on iOS. Pages stack inside an outer scroll view, so the view reports its full height.
struct PageEditorHost: UIViewRepresentable {
    let store: GraphStore
    let pageID: String
    var journal: JournalDate?
    var autofocus = false
    @Binding var highlights: BlockHighlights

    func makeUIView(context _: Context) -> OutlineTextView {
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
        view.autocompleteSource = store.autocompleteSource
        let store = store
        view.onOpenLink = { target, newPane in store.openLink(target, newPane: newPane) }
        view.onContentSizeChange = { [weak view] in view?.invalidateIntrinsicContentSize() }
        view.onHighlightChange = $highlights.deferredSetter()
        return view
    }

    func updateUIView(_ view: OutlineTextView, context _: Context) {
        if view.theme != store.theme { view.applyTheme(store.theme) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: OutlineTextView, context _: Context) -> CGSize? {
        let w = proposal.width ?? 390
        let width = (w.isFinite && w > 0) ? w : 390
        return CGSize(width: width, height: uiView.contentHeight(forWidth: width))
    }

    static func dismantleUIView(_ view: OutlineTextView, coordinator _: ()) { view.flushPendingSave() }
}
#endif
