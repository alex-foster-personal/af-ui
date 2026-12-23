import SwiftUI

extension Color {
    /// A colour from a 24-bit RGB literal, so the palette reads the way it is specified.
    public init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255)
    }
}

/// The shared palette. Dark only: `afWindow()` pins the scheme, so nothing here needs a
/// light variant. Each entry is kept as its hex as well as its `Color`, so the selftest
/// can do arithmetic on it (contrast, distance) without reaching into AppKit.
public enum Palette {
    public struct Swatch: Equatable, Sendable {
        public let hex: UInt32
        public var color: Color { Color(hex: hex) }
    }

    /// The window itself, behind everything.
    public static let bg = Swatch(hex: 0x0B0D11)
    /// A raised or inset area: cards, log panes, tiles, the actions strip.
    public static let surface = Swatch(hex: 0x121720)
    /// One step above `surface`: a hovered row, a pressed secondary button.
    public static let surfaceHigh = Swatch(hex: 0x1A212C)
    /// Hairline between surfaces.
    public static let border = Swatch(hex: 0x1C222C)
    /// A border that has to be seen: a button outline, a focused field.
    public static let borderStrong = Swatch(hex: 0x2A3340)
    /// Primary text.
    public static let fg = Swatch(hex: 0xE6E9EF)
    /// Supporting text.
    public static let muted = Swatch(hex: 0x9AA4B2)
    /// The one brand colour: the primary button, selection, links. Never a status. It sits
    /// close to `warn`, so it must not colour a light, badge or row that could be read as
    /// "degraded".
    public static let accent = Swatch(hex: 0xFFB43A)
    /// The accent, quietened: a pressed primary button.
    public static let accentDim = Swatch(hex: 0x7A5A1F)
    /// Text on top of `accent`.
    public static let onAccent = Swatch(hex: 0x1A1205)
    public static let danger = Swatch(hex: 0xFF5A5A)
    public static let warn = Swatch(hex: 0xE8A13A)
    public static let ok = Swatch(hex: 0x3DDC84)
    public static let stale = Swatch(hex: 0xE6D34A)
    public static let info = Swatch(hex: 0x5AA9FF)

    // ------------------------------------------------------------ arithmetic

    static func channels(_ hex: UInt32) -> (Double, Double, Double) {
        (Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255)
    }

    /// WCAG relative luminance.
    public static func luminance(_ s: Swatch) -> Double {
        func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let (r, g, b) = channels(s.hex)
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    /// WCAG contrast ratio, 1 (none) to 21 (black on white).
    public static func contrast(_ a: Swatch, _ b: Swatch) -> Double {
        let (hi, lo) = (max(luminance(a), luminance(b)), min(luminance(a), luminance(b)))
        return (hi + 0.05) / (lo + 0.05)
    }
}
