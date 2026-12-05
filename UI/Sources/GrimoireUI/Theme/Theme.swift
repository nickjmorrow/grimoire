import Foundation
import SharedUI
import SwiftUI
#if canImport(AppKit)
import AppKit

public typealias PlatformColor = NSColor
public typealias PlatformImage = NSImage
public typealias PlatformFont = NSFont
#elseif canImport(UIKit)
import UIKit

public typealias PlatformColor = UIColor
public typealias PlatformImage = UIImage
public typealias PlatformFont = UIFont
#endif

public struct Theme: Codable, Sendable, Equatable {
    public enum Appearance: String, Codable, Sendable { case dark, light }

    public var name: String
    public var appearance: Appearance
    public var colors: Colors
    public var fonts: Fonts
    public var spacing: Spacing
    public var radius: Double

    /// Every value is a hex string "#RGB", "#RRGGBB" or "#RRGGBBAA".
    public struct Colors: Codable, Sendable, Equatable {
        public var background, surface, surfaceRaised, text, textDim, textFaint, accent, link, tag, bullet,
                   selection, code, codeBackground, border, success, warning, danger: String
    }

    public struct Fonts: Codable, Sendable, Equatable {
        public var bodySize: Double
        public var titleSize: Double
        public var codeSize: Double
        public var lineHeightMultiple: Double
        public var family: String?      // nil = system
        public var codeFamily: String?  // nil = system monospaced
    }

    public struct Spacing: Codable, Sendable, Equatable {
        public var indent: Double
        public var blockGap: Double
        public var pagePadding: Double
    }

    /// The two built-in themes take their colors from SharedUI's Grimoire theme, so the app and the shared components can't drift apart.
    /// What SharedUI has no token for stays here: the type sizes and spacing of the outline. The names are what theme files and the
    /// palette's "Theme:" rows refer to, so they stay.
    public static let midnightSun = Theme(name: "Midnight Sun", appearance: .dark, shared: .grimoire)
    public static let midnightSunLight = Theme(name: "Midnight Sun Light", appearance: .light, shared: .grimoire)

    init(name: String, appearance: Appearance, shared: SharedTheme) {
        let scheme: ColorScheme = appearance == .dark ? .dark : .light
        let s = shared.swatch(for: scheme)
        func extra(_ key: String) -> String { (shared.extra(key, for: scheme) ?? RGB(0xFF00FF)).description }
        self.name = name
        self.appearance = appearance
        colors = Colors(background: s.background.description, surface: s.bar.description, surfaceRaised: s.field.description,
                        text: s.text.description, textDim: s.dim.description, textFaint: s.faint.description,
                        accent: s.accent.description, link: s.info.description, tag: extra("tag"), bullet: s.faint.description,
                        selection: Self.selection(over: s.accent), code: extra("code"), codeBackground: extra("codeBackground"),
                        border: s.line.description, success: s.done.description, warning: s.warning.description, danger: s.danger.description)
        fonts = Fonts(bodySize: 15, titleSize: 28, codeSize: 13.5, lineHeightMultiple: 1.35, family: nil, codeFamily: nil)
        spacing = Self.outlineSpacing
        radius = 8
    }

    /// The outline's spacing, in SharedUI's steps. A child sits `Space.l + Space.l` in from its parent. Rows are `blockGap` apart:
    /// each row's highlight pads its text by `Space.xs` above and below, and `Space.s` is left between two highlights, more than
    /// the `Space.xs` the edit ring needs. The text view's side inset is the highlight's side padding (`Space.s`), so a top-level
    /// row's highlight is flush with the card's padded edge.
    static let outlineSpacing = Spacing(indent: Double(Space.l + Space.l), blockGap: Double(Space.s + Space.xs * 2), pagePadding: Double(Space.s))

    /// The text selection: the accent at the strength of SharedUI's selection overlay, as "#RRGGBBAA".
    static func selection(over accent: RGB) -> String {
        accent.description + String(format: "%02x", Int((ThemeOverlay.selection.opacity * 255).rounded()))
    }
}

extension Theme {
    /// This theme as SharedUI reads it, for `.sharedTheme(_:)` at the window root. The app picks its theme itself (the command palette,
    /// a theme file in the graph), so both appearances carry the same colors: the chosen theme draws whatever the system is set to.
    /// A built-in theme is SharedUI's Grimoire theme exactly; a theme file is mapped onto the shared roles.
    public var shared: SharedTheme {
        let swatch: Swatch
        if self == .midnightSun {
            swatch = SharedTheme.grimoire.dark
        } else if self == .midnightSunLight, let light = SharedTheme.grimoire.light {
            swatch = light
        } else {
            let c = colors
            swatch = Swatch(background: Self.rgb(c.background), bar: Self.rgb(c.surface), card: Self.rgb(c.surface),
                            field: Self.rgb(c.surfaceRaised), raised: Self.rgb(c.surfaceRaised), line: Self.rgb(c.border),
                            text: Self.rgb(c.text), dim: Self.rgb(c.textDim), faint: Self.rgb(c.textFaint),
                            accent: Self.rgb(c.accent), accentBright: Self.rgb(c.accent), onAccent: Self.rgb(c.background),
                            done: Self.rgb(c.success), danger: Self.rgb(c.danger), warning: Self.rgb(c.warning),
                            info: Self.rgb(c.link), record: Self.rgb(c.accent))
        }
        // Everything but the colors (the outlined cards, the title face) is the Grimoire theme's, so a theme file only recolors.
        var theme = SharedTheme.grimoire
        theme.name = name
        theme.dark = swatch
        theme.light = swatch
        theme.extras = [
            "tag": Self.extra(colors.tag), "bullet": Self.extra(colors.bullet),
            "code": Self.extra(colors.code), "codeBackground": Self.extra(colors.codeBackground, isSurface: true),
        ]
        return theme
    }

    /// A theme file's hex string as a shared extra, keeping its alpha.
    private static func extra(_ hex: String, isSurface: Bool = false) -> SharedTheme.Extra {
        .init(dark: rgb(hex), isSurface: isSurface, opacity: HexColor.rgba(hex)?.a ?? 1)
    }

    /// A theme file's hex string as a shared color (alpha is dropped). Invalid hex is magenta, like everywhere else.
    static func rgb(_ hex: String) -> RGB {
        guard let c = HexColor.rgba(hex) else { return RGB(0xFF00FF) }
        func byte(_ v: Double) -> UInt32 { UInt32((v * 255).rounded()) }
        return RGB(byte(c.r) << 16 | byte(c.g) << 8 | byte(c.b))
    }
}

public enum HexColor {
    /// Parses "#RGB", "#RRGGBB" or "#RRGGBBAA" (leading # optional). Returns nil when invalid.
    public static func rgba(_ hex: String) -> (r: Double, g: Double, b: Double, a: Double)? {
        var digits = hex.trimmingCharacters(in: .whitespaces)
        if digits.hasPrefix("#") { digits.removeFirst() }
        guard digits.allSatisfy(\.isHexDigit) else { return nil }
        if digits.count == 3 { digits = digits.flatMap { [$0, $0] }.map(String.init).joined() }
        guard digits.count == 6 || digits.count == 8, let value = UInt64(digits, radix: 16) else { return nil }
        let hasAlpha = digits.count == 8
        let rgb = hasAlpha ? value >> 8 : value
        let alpha = hasAlpha ? Double(value & 0xFF) / 255 : 1
        return (Double((rgb >> 16) & 0xFF) / 255, Double((rgb >> 8) & 0xFF) / 255, Double(rgb & 0xFF) / 255, alpha)
    }
}

extension Theme.Colors {
    /// Invalid hex falls back to magenta so a typo in a theme file is visible, not a crash.
    public func platformColor(_ keyPath: KeyPath<Theme.Colors, String>) -> PlatformColor {
        let c = HexColor.rgba(self[keyPath: keyPath]) ?? (1, 0, 1, 1)
        return PlatformColor(red: c.r, green: c.g, blue: c.b, alpha: c.a)
    }
}

extension Theme {
    public func bodyFont() -> PlatformFont { font(family: fonts.family, size: fonts.bodySize, weight: .regular, mono: false) }
    /// Titles drawn by AppKit or UIKit: a theme file's own family, else SharedUI's Grimoire title face at its regular slot
    /// (Plus Jakarta Sans SemiBold, the weight Quiet Studio draws titles in; SharedUI registers it), else the system sans. SwiftUI titles use `.titleFace(size:relativeTo:)`, which reads the same face.
    public func titleFont() -> PlatformFont {
        if fonts.family == nil, let face = shared.titleFace, let custom = PlatformFont(name: face.name(bold: false), size: fonts.titleSize) {
            return custom
        }
        return font(family: fonts.family, size: fonts.titleSize, weight: .semibold, mono: false)
    }
    public func codeFont() -> PlatformFont { font(family: fonts.codeFamily, size: fonts.codeSize, weight: .regular, mono: true) }

    private func font(family: String?, size: Double, weight: PlatformFont.Weight, mono: Bool) -> PlatformFont {
        if let family, let custom = PlatformFont(name: family, size: size) { return custom }
        if mono { return PlatformFont.monospacedSystemFont(ofSize: size, weight: weight) }
        // swiftlint:disable:next shared_ui_fixed_font_size
        return PlatformFont.systemFont(ofSize: size, weight: weight)
    }
}
