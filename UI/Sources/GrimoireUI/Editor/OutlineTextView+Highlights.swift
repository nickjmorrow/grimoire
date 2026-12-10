#if os(macOS)
import AppKit

/// The row highlights: the editor reports where the block being edited and the block under the pointer are, and the SwiftUI
/// host (`PageEditor`) draws SharedUI's `.editHighlight` there, behind the transparent text.
extension OutlineTextView {
    /// Recomputes where the edit and hover highlights go and tells the host when they moved. The block being edited is the one
    /// the selection is in (all of them for a selection across blocks) while the editor has focus.
    func updateHighlights(focused: Bool? = nil) {
        guard let storage = textStorage, storage.editedMask.isEmpty, let layout = textLayoutManager else { return }
        let isFocused = focused ?? (window?.firstResponder === self)
        let origin = textContainerOrigin
        func rect(_ rows: ClosedRange<Int>) -> CGRect? {
            BlockHighlightGeometry.rect(rows: rows, storage: storage, layout: layout, origin: origin, inset: textContainerInset.width,
                                        width: bounds.width, theme: theme)
        }
        let editingRows = isFocused && !caretBelowLastBullet ? selection.rowRange : nil
        let editing = editingRows.flatMap(rect)
        let hovered = hoveredRow.flatMap { row in editingRows?.contains(row) == true ? nil : rect(row...row) }
        let lastBottom = BlockHighlightGeometry.lastBlockBottom(storage: storage, layout: layout, origin: origin, inset: textContainerInset.width,
                                                                width: bounds.width, theme: theme)
        let voices = BlockHighlightGeometry.voiceSlots(storage: storage, layout: layout, origin: origin, inset: textContainerInset.width,
                                                       width: bounds.width, gutter: outlineDelegate.metrics.gutter + outlineDelegate.metrics.linePadding,
                                                       theme: theme)
        let next = BlockHighlights(editing: editing, hovered: hovered, roomBelow: lastBottom.map { max(0, bounds.height - $0) } ?? 0,
                                   voiceNotes: voices)
        guard next != highlights else { return }
        highlights = next
        onHighlightChange?(next)
    }

    override public func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        hoverArea = area
    }

    override public func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        let p = convert(event.locationInWindow, from: nil)
        let row = clickIsBelowLastBullet(p) ? nil : fragmentHit(at: p)?.row
        guard row != hoveredRow else { return }
        hoveredRow = row
        updateHighlights()
    }

    override public func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        guard hoveredRow != nil else { return }
        hoveredRow = nil
        updateHighlights()
    }
}
#endif
