import SwiftUI

// Two looks. `.standard` is the amber palette and the default. `.glow` swaps only the brand
// layer (accent, its gradient partner, the window background and its wash) and never a status
// colour: ok, warn, danger and stale always come from `Palette`.

public enum AFTheme: String, Sendable, CaseIterable {
    case standard, glow

    /// The brand colour: the primary button, a selected tab, a toggle.
    public var accent: Palette.Swatch {
        switch self {
        case .standard: return Palette.accent
        case .glow: return Palette.Swatch(hex: 0xA78BFA)
        }
    }

    /// The second stop of the accent gradient. Equal to `accent` in `.standard`, so a gradient
    /// button there is a flat amber one.
    public var accentEnd: Palette.Swatch {
        switch self {
        case .standard: return Palette.accent
        case .glow: return Palette.Swatch(hex: 0x6366F1)
        }
    }

    /// Text on top of the accent.
    public var onAccent: Palette.Swatch {
        switch self {
        case .standard: return Palette.onAccent
        case .glow: return Palette.Swatch(hex: 0xFFFFFF)
        }
    }

    /// The window itself, behind everything.
    public var background: Palette.Swatch {
        switch self {
        case .standard: return Palette.bg
        case .glow: return Palette.Swatch(hex: 0x08080C)
        }
    }

    /// The radial wash behind the content: rgba(91,63,190,0.32) in `.glow`, none in `.standard`.
    public var wash: Color {
        switch self {
        case .standard: return .clear
        case .glow: return Color(.sRGB, red: 91 / 255, green: 63 / 255, blue: 190 / 255, opacity: 0.32)
        }
    }

    /// Opacity of the white 40pt grid lines; 0 means no grid.
    public var gridOpacity: Double {
        switch self {
        case .standard: return 0
        case .glow: return 0.03
        }
    }

    public static let gridSpacing: CGFloat = 40

    public var gradient: LinearGradient {
        LinearGradient(colors: [accent.color, accentEnd.color], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

private struct AFThemeKey: EnvironmentKey {
    static let defaultValue: AFTheme = .standard
}

extension EnvironmentValues {
    /// The theme the window root chose with `.afWindow(theme:)`. `AFTabBar`, `afGlassCard` and
    /// `.afAccent` read it; a panel that never sets it gets `.standard`.
    public var afTheme: AFTheme {
        get { self[AFThemeKey.self] }
        set { self[AFThemeKey.self] = newValue }
    }
}

extension View {
    /// `.afWindow()` with a theme. `.standard` is identical to `.afWindow()`.
    @ViewBuilder
    public func afWindow(theme: AFTheme) -> some View {
        switch theme {
        case .standard:
            self.afWindow()
        case .glow:
            self
                .scrollContentBackground(.hidden)
                .background(AFGlowBackground(theme: theme))
                .foregroundStyle(Palette.fg.color)
                .tint(theme.accent.color)
                .preferredColorScheme(.dark)
                .environment(\.afTheme, theme)
        }
    }

    /// A translucent raised panel that lets the glow show through: the floating cards of a
    /// `.glow` window. In `.standard` it is an `afCard`-coloured panel with a larger radius.
    public func afGlassCard(padding: CGFloat = 14, radius: CGFloat = 14) -> some View {
        modifier(AFGlassCard(padding: padding, radius: radius))
    }
}

private struct AFGlassCard: ViewModifier {
    let padding: CGFloat
    let radius: CGFloat
    @Environment(\.afTheme) private var theme

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(theme == .glow ? AFGlass.fill : Palette.surface.color, in: .rect(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius)
                .strokeBorder(theme == .glow ? AFGlass.stroke : Palette.border.color))
    }
}

/// The translucent values the `.glow` look uses, named once.
public enum AFGlass {
    /// rgba(20,20,30,0.72): a floating card.
    public static let fill = Color(.sRGB, red: 20 / 255, green: 20 / 255, blue: 30 / 255, opacity: 0.72)
    /// rgba(10,10,16,0.92): an inset well for output such as logs.
    public static let well = Color(.sRGB, red: 10 / 255, green: 10 / 255, blue: 16 / 255, opacity: 0.92)
    /// White at 8%: the hairline around a card.
    public static let stroke = Color.white.opacity(0.08)
}

/// The `.glow` window background: #08080C, a violet radial wash centred a little above the
/// middle, and a 40pt grid of white hairlines at 3%.
public struct AFGlowBackground: View {
    let theme: AFTheme

    public init(theme: AFTheme = .glow) { self.theme = theme }

    public var body: some View {
        GeometryReader { geo in
            ZStack {
                theme.background.color
                RadialGradient(colors: [theme.wash, .clear], center: UnitPoint(x: 0.5, y: 0.38),
                               startRadius: 0, endRadius: max(geo.size.width, geo.size.height) * 0.45)
                if theme.gridOpacity > 0 {
                    Canvas { ctx, size in
                        var path = Path()
                        var x: CGFloat = 0
                        while x <= size.width { path.addRect(CGRect(x: x, y: 0, width: 1, height: size.height)); x += AFTheme.gridSpacing }
                        var y: CGFloat = 0
                        while y <= size.height { path.addRect(CGRect(x: 0, y: y, width: size.width, height: 1)); y += AFTheme.gridSpacing }
                        ctx.fill(path, with: .color(.white.opacity(theme.gridOpacity)))
                    }
                }
            }
        }
        .ignoresSafeArea()
    }
}

/// The primary action drawn as the theme's accent gradient with a soft glow. In `.standard`
/// it is a flat amber button, the same weight as `.afPrimary`.
public struct AFAccentButtonStyle: ButtonStyle {
    @Environment(\.afTheme) private var theme
    @Environment(\.isEnabled) private var enabled
    let height: CGFloat

    public init(height: CGFloat = 32) { self.height = height }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 16)
            .frame(minHeight: height)
            .foregroundStyle(theme.onAccent.color)
            .background(theme.gradient, in: .rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(theme == .glow ? 0.18 : 0)))
            .shadow(color: theme == .glow ? theme.accent.color.opacity(enabled ? 0.45 : 0) : .clear, radius: 12, y: 4)
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
            .contentShape(.rect(cornerRadius: 10))
    }
}

extension ButtonStyle where Self == AFAccentButtonStyle {
    /// The gradient primary button. One per screen, like `.afPrimary`.
    public static var afAccent: AFAccentButtonStyle { AFAccentButtonStyle() }
}
