import Foundation
import GrimoireCore
import SharedUI
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

public extension OutlineAttr {
    /// Set on paragraphs that have child blocks (drives the collapse ring and click-to-collapse).
    static let hasChildren = NSAttributedString.Key("grim.hasChildren")
}

/// Visual constants the layout fragments need (set from the theme).
public struct OutlineMetrics {
    public var indent: CGFloat = 22
    public var gutter: CGFloat = 20
    public var bulletRadius: CGFloat = 3
    public var bullet: PlatformColor = .gray
    public var accent: PlatformColor = .yellow
    public var success: PlatformColor = .green
    public var danger: PlatformColor = .red
    public var textFaint: PlatformColor = .gray
    /// The rail to the left of a block's children, and the check drawn on a done task's fill.
    public var line: PlatformColor = .gray
    public var textDim: PlatformColor = .gray
    public var checkInk: PlatformColor = .black
    /// The space below each block (the paragraph spacing), which a rail bridges to reach the block above.
    public var blockGap: CGFloat = 0
    public var fontSize: CGFloat = 15
    public var lineHeightMultiple: CGFloat = 1.35
    public var linePadding: CGFloat = 5          // NSTextContainer.lineFragmentPadding
    public init() {}
    public init(theme: Theme) {
        indent = CGFloat(theme.spacing.indent)
        gutter = 20
        bullet = theme.colors.platformColor(\.bullet)
        accent = theme.colors.platformColor(\.accent)
        success = theme.colors.platformColor(\.success)
        danger = theme.colors.platformColor(\.danger)
        textFaint = theme.colors.platformColor(\.textFaint)
        textDim = theme.colors.platformColor(\.textDim)
        line = theme.colors.platformColor(\.border)
        checkInk = theme.colors.platformColor(\.background)
        blockGap = CGFloat(theme.spacing.blockGap)
        fontSize = CGFloat(theme.fonts.bodySize)
        lineHeightMultiple = CGFloat(theme.fonts.lineHeightMultiple)
    }
}

/// Draws the bullet, task checkbox or collapse ring in the left gutter of a block paragraph.
final class OutlineLayoutFragment: NSTextLayoutFragment {
    var metrics = OutlineMetrics()
    var depth = 0
    var collapsed = false
    var hasChildren = false
    var task: TaskState?
    var diagram: PlatformImage?
    var diagramError: String?

    /// Drawing is relative to where the text starts, so the gutter lies at negative x; widen the surface to include it.
    override var renderingSurfaceBounds: CGRect {
        let left = metrics.gutter + metrics.linePadding + 6
        let gutter = CGRect(x: -left, y: 0, width: left, height: layoutFragmentFrame.height)
        // Inline chips reach a little past their text.
        let text = super.renderingSurfaceBounds.insetBy(dx: -InlineChip.padding, dy: -2)
        guard depth > 0 else { return text.union(gutter) }
        // The rails of a child reach up through the gap above it, and lie left of where its text starts.
        let railsWidth = CGFloat(depth) * metrics.indent + left
        let rails = CGRect(x: -railsWidth, y: -metrics.blockGap, width: railsWidth, height: layoutFragmentFrame.height + metrics.blockGap)
        return text.union(gutter).union(rails)
    }

    override func draw(at point: CGPoint, in context: CGContext) {
        InlineChips.draw(self, at: point, padding: metrics.linePadding, in: context)
        super.draw(at: point, in: context)
        drawDiagram(at: point, in: context)
        guard let line = textLineFragments.first else { return }
        let b = line.typographicBounds
        // Centre the marker in the gutter just left of where the text actually starts (robust to indents and padding).
        let cx = point.x + b.origin.x - metrics.linePadding - metrics.gutter / 2
        // Centre on the x-height of the first line rather than the whole line box (which includes the line-height padding).
        let cy = point.y + b.origin.y + line.glyphOrigin.y - metrics.fontSize * 0.34
        let r = metrics.bulletRadius
        context.saveGState()
        defer { context.restoreGState() }
        drawRails(bulletX: cx, at: point, in: context)
        if let task {
            let side: CGFloat = 14
            let box = CGRect(x: cx - side / 2, y: cy - side / 2, width: side, height: side)
            let path = CGPath(roundedRect: box, cornerWidth: 4, cornerHeight: 4, transform: nil)
            switch task {
            case .done:
                context.setFillColor(metrics.success.cgColor); context.addPath(path); context.fillPath()
                context.setStrokeColor(metrics.checkInk.cgColor)
                context.setLineWidth(1.8); context.setLineCap(.round); context.setLineJoin(.round)
                context.move(to: CGPoint(x: box.minX + 3, y: box.midY)); context.addLine(to: CGPoint(x: box.minX + 5.5, y: box.midY + 2.6))
                context.addLine(to: CGPoint(x: box.maxX - 3, y: box.midY - 2.6)); context.strokePath()
            case .doing:
                context.setStrokeColor(metrics.accent.cgColor); context.setLineWidth(1.6); context.addPath(path); context.strokePath()
                context.setFillColor(metrics.accent.cgColor)
                context.fill(CGRect(x: box.minX + 3.5, y: box.minY + 3.5, width: side / 2 - 0.5, height: side - 7))
            case .todo:
                context.setStrokeColor(metrics.textDim.cgColor); context.setLineWidth(1.5); context.addPath(path); context.strokePath()
            }
            return
        }
        if collapsed && hasChildren {
            // a ring with a soft halo says "there is more in here"
            context.setFillColor(metrics.bullet.withAlphaComponent(0.28).cgColor)
            context.fillEllipse(in: CGRect(x: cx - r - 3.5, y: cy - r - 3.5, width: (r + 3.5) * 2, height: (r + 3.5) * 2))
        }
        context.setFillColor(metrics.bullet.cgColor)
        context.fillEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
    }
}

extension OutlineLayoutFragment {
    /// A 1 pt rail in the line color under each ancestor's bullet, from the middle of the gap above this block to the
    /// bottom of this block's text, so a parent's children read as one group. Consecutive children's rails join up.
    private func drawRails(bulletX: CGFloat, at point: CGPoint, in context: CGContext) {
        guard depth > 0 else { return }
        // Half way through the gap: clear of the parent's highlight, which pads its text by `Space.xs`.
        let top = point.y - metrics.blockGap / 2
        let bottom = point.y + max(layoutFragmentFrame.height - metrics.blockGap, textLineFragments.last?.typographicBounds.maxY ?? 0)
        context.setFillColor(metrics.line.cgColor)
        for level in 0..<depth {
            let x = bulletX - CGFloat(depth - level) * metrics.indent
            context.fill(CGRect(x: x.rounded(.down), y: top, width: 1, height: bottom - top))
        }
    }

    static let maxDiagramWidth: CGFloat = 680

    /// Size a diagram image is drawn at (shrunk to fit, never enlarged).
    static func diagramSize(_ image: PlatformImage) -> CGSize {
        let w = min(image.size.width, maxDiagramWidth)
        return CGSize(width: w, height: image.size.height * (w / max(1, image.size.width)))
    }

    private func drawDiagram(at point: CGPoint, in context: CGContext) {
        guard diagram != nil || diagramError != nil, let first = textLineFragments.first, let last = textLineFragments.last else { return }
        let x = point.x + first.typographicBounds.origin.x
        let y = point.y + last.typographicBounds.maxY + 8
        #if canImport(AppKit)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        defer { NSGraphicsContext.restoreGraphicsState() }
        if let image = diagram {
            let size = Self.diagramSize(image)
            image.draw(in: NSRect(x: x, y: y, width: size.width, height: size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        } else if let message = diagramError {
            NSAttributedString(string: "Diagram error: " + message, attributes: [.font: NSFont.preferredFont(forTextStyle: .callout), .foregroundColor: metrics.danger]).draw(at: NSPoint(x: x, y: y))
        }
        #else
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }
        if let image = diagram {
            let size = Self.diagramSize(image)
            image.draw(in: CGRect(x: x, y: y, width: size.width, height: size.height))
        } else if let message = diagramError {
            NSAttributedString(string: "Diagram error: " + message, attributes: [.font: UIFont.preferredFont(forTextStyle: .caption1), .foregroundColor: metrics.danger]).draw(at: CGPoint(x: x, y: y))
        }
        #endif
    }
}

/// Hides collapsed descendants and builds the layout fragments.
public final class OutlineTextDelegate: NSObject, NSTextContentStorageDelegate, NSTextLayoutManagerDelegate {
    public var metrics = OutlineMetrics()

    public func textContentManager(_: NSTextContentManager, shouldEnumerate element: NSTextElement, options _: NSTextContentManager.EnumerationOptions = []) -> Bool {
        guard let p = element as? NSTextParagraph, p.attributedString.length > 0 else { return true }
        return p.attributedString.attribute(OutlineAttr.hidden, at: 0, effectiveRange: nil) == nil
    }

    public func textLayoutManager(_: NSTextLayoutManager, textLayoutFragmentFor _: NSTextLocation, in element: NSTextElement) -> NSTextLayoutFragment {
        let f = OutlineLayoutFragment(textElement: element, range: element.elementRange)
        f.metrics = metrics
        if let p = element as? NSTextParagraph, p.attributedString.length > 0 {
            let a = p.attributedString
            f.depth = a.attribute(OutlineAttr.depth, at: 0, effectiveRange: nil) as? Int ?? 0
            f.collapsed = a.attribute(OutlineAttr.collapsed, at: 0, effectiveRange: nil) as? Bool ?? false
            f.hasChildren = a.attribute(OutlineAttr.hasChildren, at: 0, effectiveRange: nil) as? Bool ?? false
            f.diagram = a.attribute(OutlineAttr.diagram, at: 0, effectiveRange: nil) as? PlatformImage
            f.diagramError = a.attribute(OutlineAttr.diagramError, at: 0, effectiveRange: nil) as? String
            let text = a.string
            f.task = text.hasPrefix("TODO ") ? .todo : text.hasPrefix("DOING ") ? .doing : text.hasPrefix("DONE ") ? .done : nil
        }
        return f
    }
}

/// Where the editor's row highlights go, in the text view's own (top-left origin) coordinates: the block being edited, and the
/// block under the pointer (Mac). The SwiftUI host draws them behind the transparent text view with SharedUI's `.editHighlight`.
public struct BlockHighlights: Equatable, Sendable {
    public var editing: CGRect?
    public var hovered: CGRect?
    /// How far the editor reaches below the last block's highlight (the empty line under it, where a click adds a bullet, and the
    /// Mac's click strip). The host lets that much hang into the card's padding, so the card ends `Space.xl` under the last row.
    public var roomBelow: CGFloat = 0
    /// Where voice notes' players go: the room left under each voice-note block.
    public var voiceNotes: [VoiceNoteSlot] = []
    public init(editing: CGRect? = nil, hovered: CGRect? = nil, roomBelow: CGFloat = 0, voiceNotes: [VoiceNoteSlot] = []) {
        self.editing = editing; self.hovered = hovered; self.roomBelow = roomBelow; self.voiceNotes = voiceNotes
    }
}

/// One voice note's player: the block it belongs to, what its text says, and where it goes in the text view.
public struct VoiceNoteSlot: Equatable, Sendable {
    public var blockID: String?
    public var info: VoiceNote.Info
    public var rect: CGRect
    /// Keeps each player's state (playing, position) with its own block as blocks move.
    var key: String { blockID ?? info.assetPath }
}

enum BlockHighlightGeometry {
    /// The highlight around rows `rows`: their text padded by `Space.xs` above and below, from `Space.s` left of the shallowest
    /// row's bullet column to `Space.s` past the text column's right edge. nil for a row that isn't laid out (hidden, or the
    /// empty line under the last bullet).
    static func rect(rows: ClosedRange<Int>, storage: NSTextStorage, layout: NSTextLayoutManager, origin: CGPoint, inset: CGFloat,
                     width: CGFloat, theme: Theme) -> CGRect? {
        guard let content = layout.textContentManager else { return nil }
        let ranges = OutlineStorage.rowRanges(in: storage)
        var top = CGFloat.infinity, bottom = -CGFloat.infinity, depth = Int.max
        for row in rows where ranges.indices.contains(row) && ranges[row].length > 0 {
            let range = ranges[row]
            if storage.attribute(OutlineAttr.hidden, at: range.location, effectiveRange: nil) != nil { continue }
            guard let loc = content.location(content.documentRange.location, offsetBy: range.location),
                  let found = layout.textLayoutFragment(for: loc) else { continue }
            // A restyle may have dropped the layout (a fragment's frame is zero until laid out again); lay out up to this block.
            if let upTo = NSTextRange(location: content.documentRange.location, end: found.rangeInElement.endLocation) {
                layout.ensureLayout(for: upTo)
            }
            let fragment = layout.textLayoutFragment(for: loc) ?? found
            let frame = fragment.layoutFragmentFrame
            // The line height multiple adds its room above the glyphs: move the box down by half of it so the text sits centred.
            let line = fragment.textLineFragments.first?.typographicBounds.height ?? 0
            let shift = max(0, line - naturalLineHeight(theme)) / 2
            // The last block also holds the empty line under it (TextKit's line for the final newline): leave that out. Otherwise
            // the frame less the gap below it, which takes in a diagram drawn under the text.
            let tail = fragment.textLineFragments.count > 1 && fragment.textLineFragments.last?.characterRange.length == 0
            let lastLine = (tail ? fragment.textLineFragments.dropLast().last : fragment.textLineFragments.last)?.typographicBounds.maxY ?? 0
            var textBottom = tail ? lastLine : max(frame.height - CGFloat(theme.spacing.blockGap), lastLine)
            // The last block's spacing lies under the empty tail line: take in a voice note's player all the same.
            if tail, storage.attribute(OutlineAttr.voiceNote, at: range.location, effectiveRange: nil) != nil { textBottom += VoiceNotePlayer.reserved }
            top = min(top, frame.minY + shift)
            bottom = max(bottom, frame.minY + textBottom + shift)
            depth = min(depth, storage.attribute(OutlineAttr.depth, at: range.location, effectiveRange: nil) as? Int ?? 0)
        }
        guard top < bottom, top.isFinite else { return nil }
        let x = inset + CGFloat(depth) * CGFloat(theme.spacing.indent) - Space.s
        return CGRect(x: x, y: origin.y + top - Space.xs, width: max(0, width - inset + Space.s - x), height: bottom - top + Space.xs * 2)
    }
}

extension BlockHighlightGeometry {
    /// The players' places: under each shown voice-note block's text, in the room its paragraph spacing left, from the text
    /// column's left edge.
    static func voiceSlots(storage: NSTextStorage, layout: NSTextLayoutManager, origin: CGPoint, inset: CGFloat, width: CGFloat,
                           gutter: CGFloat, theme: Theme) -> [VoiceNoteSlot] {
        var rows: [Int] = []
        let full = NSRange(location: 0, length: storage.length)
        var found = false
        storage.enumerateAttribute(OutlineAttr.voiceNote, in: full) { v, _, stop in if v != nil { found = true; stop.pointee = true } }
        guard found else { return [] }
        let ranges = OutlineStorage.rowRanges(in: storage)
        for (i, r) in ranges.enumerated() where r.length > 0 && storage.attribute(OutlineAttr.voiceNote, at: r.location, effectiveRange: nil) != nil {
            rows.append(i)
        }
        let s = storage.string as NSString
        return rows.compactMap { row in
            let range = ranges[row]
            let text = OutlineStorage.rowText(s.substring(with: range).trimmingCharacters(in: .newlines))
            guard let info = VoiceNote.info(in: text), storage.attribute(OutlineAttr.hidden, at: range.location, effectiveRange: nil) == nil,
                  let content = layout.textContentManager,
                  let loc = content.location(content.documentRange.location, offsetBy: range.location),
                  let found = layout.textLayoutFragment(for: loc) else { return nil }
            if let upTo = NSTextRange(location: content.documentRange.location, end: found.rangeInElement.endLocation) { layout.ensureLayout(for: upTo) }
            let fragment = layout.textLayoutFragment(for: loc) ?? found
            // Just under the block's last line of text (not the empty line after the last block), in the room the spacing left.
            let lines = fragment.textLineFragments.filter { $0.characterRange.length > 0 }
            let textBottom = lines.last?.typographicBounds.maxY ?? 0
            let shift = max(0, (fragment.textLineFragments.first?.typographicBounds.height ?? 0) - naturalLineHeight(theme)) / 2
            let depth = storage.attribute(OutlineAttr.depth, at: range.location, effectiveRange: nil) as? Int ?? 0
            let x = inset + CGFloat(depth) * CGFloat(theme.spacing.indent) + gutter
            let y = origin.y + fragment.layoutFragmentFrame.minY + textBottom + shift + Space.s
            return VoiceNoteSlot(blockID: storage.attribute(OutlineAttr.blockID, at: range.location, effectiveRange: nil) as? String, info: info,
                                 rect: CGRect(x: x, y: y, width: max(0, width - inset - x), height: VoiceNotePlayer.height))
        }
    }

    static func naturalLineHeight(_ theme: Theme) -> CGFloat {
        let font = theme.bodyFont()
        return font.ascender - font.descender + font.leading
    }

    /// The bottom of the last laid-out block's highlight, looking back past hidden rows (at most a page's worth).
    static func lastBlockBottom(storage: NSTextStorage, layout: NSTextLayoutManager, origin: CGPoint, inset: CGFloat, width: CGFloat,
                                theme: Theme) -> CGFloat? {
        let count = OutlineStorage.rowRanges(in: storage).count
        for row in stride(from: count - 1, through: max(0, count - 200), by: -1) {
            if let r = rect(rows: row...row, storage: storage, layout: layout, origin: origin, inset: inset, width: width, theme: theme) {
                return r.maxY
            }
        }
        return nil
    }
}
