#if os(macOS)
import AppKit

/// Mermaid diagrams: a block whose text holds a mermaid fence gets its picture (or the error) drawn under it.
extension OutlineTextView {
    /// Draws the Mermaid fence of every block that has one, and clears the picture from blocks that no longer do.
    public func refreshDiagrams() {
        guard let storage = textStorage else { return }
        let doc = currentDoc
        let ranges = OutlineStorage.rowRanges(in: storage)
        for (i, row) in doc.rows.enumerated() where i < ranges.count {
            let r = ranges[i]
            let applied = storage.attribute(OutlineAttr.diagramKey, at: r.location, effectiveRange: nil) as? String
            guard let source = DiagramSource.mermaid(in: row.text) else {
                if applied != nil { setDiagram(nil, error: nil, key: nil, blockID: row.blockID, rowIndex: i) }
                continue
            }
            let key = DiagramSource.key(source: source, theme: theme.name)
            if applied == key { continue }
            let id = row.blockID, themeAtStart = theme
            Task { @MainActor [weak self] in
                let renderer = self?.diagramRenderer ?? .shared
                let result = await renderer.render(source: source, theme: themeAtStart)
                guard let self, self.theme.name == themeAtStart.name, let idx = self.rowIndex(ofBlock: id, fallback: i),
                      DiagramSource.mermaid(in: self.currentDoc.rows[idx].text) == source else { return }
                switch result {
                case .image(let img): self.setDiagram(img, error: nil, key: key, blockID: id, rowIndex: idx)
                case .failure(let msg): self.setDiagram(nil, error: msg, key: key, blockID: id, rowIndex: idx)
                }
            }
        }
    }

    func rowIndex(ofBlock id: String?, fallback: Int) -> Int? {
        let doc = currentDoc
        if let id, let i = doc.rows.firstIndex(where: { $0.blockID == id }) { return i }
        return doc.rows.indices.contains(fallback) ? fallback : nil
    }

    func setDiagram(_ image: NSImage?, error: String?, key: String?, blockID _: String?, rowIndex: Int) {
        guard let storage = textStorage else { return }
        let ranges = OutlineStorage.rowRanges(in: storage)
        guard ranges.indices.contains(rowIndex) else { return }
        let r = ranges[rowIndex]
        restyling = true
        undoManager?.disableUndoRegistration()
        storage.beginEditing()
        for k in [OutlineAttr.diagram, OutlineAttr.diagramKey, OutlineAttr.diagramError] { storage.removeAttribute(k, range: r) }
        let style = ((base[.paragraphStyle] as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
        if let image { storage.addAttribute(OutlineAttr.diagram, value: image, range: r); style.paragraphSpacing += OutlineLayoutFragment.diagramSize(image).height + 16 }
        else if let error { storage.addAttribute(OutlineAttr.diagramError, value: error, range: r); style.paragraphSpacing += 28 }
        if let key { storage.addAttribute(OutlineAttr.diagramKey, value: key, range: r) }
        storage.addAttribute(.paragraphStyle, value: style, range: r)
        storage.endEditing()
        undoManager?.enableUndoRegistration()
        restyling = false
        textLayoutManager?.invalidateLayout(for: textLayoutManager!.documentRange)
        invalidateIntrinsicContentSize()
        onContentSizeChange?()
        needsDisplay = true
        updateHighlights()
    }
}
#endif
