import Foundation
import SharedUI
import SwiftUI
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

/// Page links, tags and properties drawn as small chips behind their text in a block that isn't being edited, as Quiet Studio
/// draws them: a link in the info color on its soft tint, a tag as a capsule on its own soft tint (label in the ink a soft `Chip`
/// uses), a property as a code chip outlined in the line color. The colors are SharedUI's; the text is unchanged (the
/// brackets and task keyword are concealed, not removed), so offsets and stored text stay as they are. The editor's layout
/// fragments and the read-only rows' text renderer both draw from the `InlineChips.key` attribute.
public final class InlineChip: NSObject {
    let fill: PlatformColor
    let stroke: PlatformColor?
    /// nil is a capsule.
    let radius: CGFloat?

    init(fill: PlatformColor, stroke: PlatformColor? = nil, radius: CGFloat?) {
        self.fill = fill; self.stroke = stroke; self.radius = radius
    }

    /// The room the chip takes beyond its text on each side (made with kerning, so the line lays out around it).
    static let padding: CGFloat = Space.xs + Space.xxs
    /// Space between a chip and the text beside it.
    static let gap: CGFloat = Space.xxs

    /// The chip's shape around a run of text whose glyphs span `x0..<x1` on a baseline, in the font `font`.
    func rect(x0: CGFloat, x1: CGFloat, baseline: CGFloat, font: PlatformFont) -> CGRect {
        let top = baseline - font.ascender - 1, bottom = baseline - font.descender + 1
        return CGRect(x: x0 - Self.padding, y: top, width: x1 - x0 + Self.padding * 2, height: bottom - top)
    }

    func path(in rect: CGRect) -> CGPath {
        let r = min(radius ?? rect.height / 2, rect.height / 2)
        return CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
    }

    func draw(in rect: CGRect, context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        let p = path(in: rect)
        context.addPath(p)
        context.setFillColor(fill.cgColor)
        context.fillPath()
        if let stroke {
            context.addPath(path(in: rect.insetBy(dx: 0.5, dy: 0.5)))
            context.setStrokeColor(stroke.cgColor)
            context.setLineWidth(1)
            context.strokePath()
        }
    }
}

enum InlineChips {
    static let key = NSAttributedString.Key("grim.chip")

    /// Marks the chips in one block's text (`textRange` in `storage`) and styles their text. Called only where the syntax is
    /// concealed: the block being edited shows its raw text.
    static func apply(spans: [StyleSpan], textRange: NSRange, storage: NSMutableAttributedString, theme: Theme) {
        let c = theme.colors
        let swatch = theme.shared.dark
        func at(_ r: NSRange) -> NSRange { NSRange(location: textRange.location + r.location, length: r.length) }
        let soft = SoftTint.chip.opacity
        for s in spans {
            switch s.style {
            case .link:
                storage.addAttribute(.foregroundColor, value: platform(swatch.softInk(swatch.info, tint: .chip)), range: at(s.range))
                mark(at(s.range), InlineChip(fill: platform(swatch.info).withAlphaComponent(soft), radius: Radius.xs), storage: storage)
            case .tag:
                let tag = Theme.rgb(c.tag)
                let ink = swatch.softInk(tag, tint: .chip)
                storage.addAttribute(.foregroundColor, value: platform(ink), range: at(s.range))
                if let small = scaled(storage, at(s.range), 0.85) { storage.addAttribute(.font, value: small, range: at(s.range)) }
                mark(at(s.range), InlineChip(fill: platform(tag).withAlphaComponent(soft), radius: nil), storage: storage)
            case .propertyKey:
                // The whole `key:: value` line is the chip: the key in the code color, everything monospaced and a size down.
                let ns = storage.string as NSString
                var end = NSMaxRange(at(s.range))
                while end < NSMaxRange(textRange), ns.character(at: end) != 0x2028 { end += 1 }
                let line = NSRange(location: at(s.range).location, length: end - at(s.range).location)
                let mono = ParagraphStyler.font(theme, bold: false, italic: false, mono: true, scale: 0.9)
                storage.enumerateAttribute(.font, in: line) { value, r, _ in
                    // Concealed syntax in the value stays concealed.
                    guard ((value as? PlatformFont)?.pointSize ?? 1) > ParagraphStyler.concealedFontSize else { return }
                    storage.addAttribute(.font, value: mono, range: r)
                }
                storage.addAttribute(.foregroundColor, value: c.platformColor(\.code), range: at(s.range))
                mark(line, InlineChip(fill: c.platformColor(\.codeBackground), stroke: c.platformColor(\.border), radius: Radius.small), storage: storage)
            default: break
            }
        }
    }

    /// Sets the chip on `r` and kerns the character before it and its last character, so the line makes room for the padding.
    private static func mark(_ r: NSRange, _ chip: InlineChip, storage: NSMutableAttributedString) {
        guard r.length > 0 else { return }
        storage.addAttribute(key, value: chip, range: r)
        let room = InlineChip.padding + InlineChip.gap
        let ns = storage.string as NSString
        if r.location > 0, ns.character(at: r.location - 1) != 0x0A, ns.character(at: r.location - 1) != 0x2028 {
            storage.addAttribute(.kern, value: room, range: NSRange(location: r.location - 1, length: 1))
        }
        storage.addAttribute(.kern, value: room, range: NSRange(location: NSMaxRange(r) - 1, length: 1))
    }

    private static func scaled(_ storage: NSAttributedString, _ r: NSRange, _ scale: CGFloat) -> PlatformFont? {
        guard let f = storage.attribute(.font, at: r.location, effectiveRange: nil) as? PlatformFont else { return nil }
        return PlatformFont(descriptor: f.fontDescriptor, size: f.pointSize * scale)
    }

    static func platform(_ rgb: RGB) -> PlatformColor {
        PlatformColor(red: CGFloat((rgb.hex >> 16) & 0xFF) / 255, green: CGFloat((rgb.hex >> 8) & 0xFF) / 255, blue: CGFloat(rgb.hex & 0xFF) / 255, alpha: 1)
    }

    /// Draws the chips of one laid-out paragraph behind its text (the editor's layout fragment), at `point` as passed to `draw`;
    /// `padding` is the text container's line fragment padding.
    static func draw(_ fragment: NSTextLayoutFragment, at point: CGPoint, padding: CGFloat, in context: CGContext) {
        guard let paragraph = fragment.textElement as? NSTextParagraph else { return }
        let text = paragraph.attributedString
        guard text.length > 0 else { return }
        text.enumerateAttribute(key, in: NSRange(location: 0, length: text.length)) { value, run, _ in
            guard let chip = value as? InlineChip, let font = text.attribute(.font, at: run.location, effectiveRange: nil) as? PlatformFont else { return }
            for line in fragment.textLineFragments {
                let lr = line.characterRange
                let start = max(run.location, lr.location), end = min(NSMaxRange(run), NSMaxRange(lr))
                guard start < end else { continue }
                let b = line.typographicBounds
                // After a kerned character the chip's first glyph sits about `padding` right of where `locationForCharacter`
                // puts it (measured in the snapshots); at the start of a line it doesn't.
                let kerned = start > lr.location && text.attribute(.kern, at: start - 1, effectiveRange: nil) != nil
                let x0 = line.locationForCharacter(at: start).x + (kerned ? padding : 0)
                // The last character's start plus its own width, without the kerning that makes the chip's trailing room.
                let last = text.attributedSubstring(from: NSRange(location: end - 1, length: 1)).string
                let lastFont = (text.attribute(.font, at: end - 1, effectiveRange: nil) as? PlatformFont) ?? font
                let x1 = line.locationForCharacter(at: end - 1).x + (last as NSString).size(withAttributes: [.font: lastFont]).width
                let baseline = b.origin.y + line.glyphOrigin.y
                let rect = chip.rect(x0: x0, x1: x1, baseline: baseline, font: font).offsetBy(dx: point.x + b.origin.x, dy: point.y)
                chip.draw(in: rect, context: context)
            }
        }
    }
}

/// The chip attribute as SwiftUI sees it in the read-only rows (`RenderedBlockText`).
struct InlineChipAttribute: TextAttribute {
    let chip: InlineChip
    static func == (a: Self, b: Self) -> Bool { a.chip === b.chip }
    func hash(into h: inout Hasher) { h.combine(ObjectIdentifier(chip)) }
}

/// Draws the chips behind the read-only rows' text, like the editor does. A chip's text can be several runs (its last character
/// carries the kerning), so runs with the same chip on a line share one shape.
struct InlineChipRenderer: TextRenderer {
    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        let kern = InlineChip.padding + InlineChip.gap
        for line in layout {
            var shapes: [(chip: InlineChip, rect: CGRect)] = []
            for run in line {
                guard let attr = run[InlineChipAttribute.self] else { continue }
                let r = run.typographicBounds.rect
                if let last = shapes.last, last.chip === attr.chip {
                    shapes[shapes.count - 1].rect = last.rect.union(r)
                } else {
                    shapes.append((attr.chip, r))
                }
            }
            for (chip, r) in shapes {
                let rect = CGRect(x: r.minX - InlineChip.padding, y: r.minY - 1, width: r.width - kern + InlineChip.padding * 2, height: r.height + 2)
                ctx.fill(Path(chip.path(in: rect)), with: .color(Color(chip.fill)))
                if let stroke = chip.stroke {
                    ctx.stroke(Path(chip.path(in: rect.insetBy(dx: 0.5, dy: 0.5))), with: .color(Color(stroke)), lineWidth: 1)
                }
            }
            for run in line { ctx.draw(run) }
        }
    }
}
