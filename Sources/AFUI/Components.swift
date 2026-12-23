import SwiftUI

/// Shared spacing and radius steps. A panel may keep its own finer scale; these are
/// the ones the components below are built from.
public enum Metric {
    public static let hair: CGFloat = 1
    public static let gap: CGFloat = 8
    public static let pad: CGFloat = 12
    public static let radius: CGFloat = 8
    public static let radiusSmall: CGFloat = 5
    public static let controlHeight: CGFloat = 26
}

// ------------------------------------------------------------------ window

extension View {
    /// Apply once, on a window's root view: background, text colour, accent and dark scheme.
    /// Lists and forms inside it drop the system backing so the palette shows through.
    public func afWindow() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(Palette.bg.color)
            .foregroundStyle(Palette.fg.color)
            .tint(Palette.accent.color)
            .preferredColorScheme(.dark)
    }

    /// A raised panel with a hairline border: the standard container for a group of content.
    public func afCard(padding: CGFloat = Metric.pad) -> some View {
        self
            .padding(padding)
            .background(Palette.surface.color, in: .rect(cornerRadius: Metric.radius))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius).strokeBorder(Palette.border.color))
    }

    /// An inset well for output that scrolls: logs, transcripts, command output.
    public func afWell() -> some View {
        self
            .background(Palette.surface.color, in: .rect(cornerRadius: Metric.radiusSmall))
            .overlay(RoundedRectangle(cornerRadius: Metric.radiusSmall).strokeBorder(Palette.border.color))
    }

    /// Lets a `List` or `Form` show the window background instead of the system's.
    public func afListSurface() -> some View {
        self.scrollContentBackground(.hidden).background(Palette.bg.color)
    }
}

// ----------------------------------------------------------------- buttons

/// The three button weights. One primary per screen: it is the thing the screen is for.
public struct AFButtonStyle: ButtonStyle {
    public enum Kind { case primary, secondary, quiet }
    let kind: Kind
    @Environment(\.isEnabled) private var enabled

    public init(_ kind: Kind) { self.kind = kind }

    public func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(.system(size: 12, weight: kind == .primary ? .semibold : .medium))
            .padding(.horizontal, Metric.pad)
            .frame(minHeight: Metric.controlHeight)
            .foregroundStyle(text)
            .background(fill(pressed), in: .rect(cornerRadius: Metric.radiusSmall))
            .overlay(RoundedRectangle(cornerRadius: Metric.radiusSmall).strokeBorder(stroke))
            .opacity(enabled ? 1 : 0.45)
            .contentShape(.rect(cornerRadius: Metric.radiusSmall))
    }

    private var text: Color {
        switch kind {
        case .primary: return Palette.onAccent.color
        case .secondary: return Palette.fg.color
        case .quiet: return Palette.muted.color
        }
    }

    private func fill(_ pressed: Bool) -> Color {
        switch kind {
        case .primary: return pressed ? Palette.accentDim.color : Palette.accent.color
        case .secondary: return pressed ? Palette.surfaceHigh.color : Palette.surface.color
        case .quiet: return pressed ? Palette.surfaceHigh.color : .clear
        }
    }

    private var stroke: Color {
        switch kind {
        case .primary, .quiet: return .clear
        case .secondary: return Palette.borderStrong.color
        }
    }
}

extension ButtonStyle where Self == AFButtonStyle {
    public static var afPrimary: AFButtonStyle { AFButtonStyle(.primary) }
    public static var afSecondary: AFButtonStyle { AFButtonStyle(.secondary) }
    public static var afQuiet: AFButtonStyle { AFButtonStyle(.quiet) }
}

// ------------------------------------------------------------------ pieces

/// A small labelled pill: a count, a mode, a tag. `tone` is its colour; pass a status
/// colour only when the chip really is reporting that status.
public struct AFChip: View {
    let text: String
    let tone: Color

    public init(_ text: String, tone: Color = Palette.muted.color) {
        self.text = text
        self.tone = tone
    }

    public var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .foregroundStyle(tone)
            .background(tone.opacity(0.14), in: .capsule)
    }
}

/// A section heading: small, spaced capitals in the supporting colour.
public struct AFSectionTitle: View {
    let text: String
    public init(_ text: String) { self.text = text }

    public var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .kerning(0.8)
            .foregroundStyle(Palette.muted.color)
    }
}

/// A hairline in the border colour, for separating regions of one surface.
public struct AFDivider: View {
    public init() {}
    public var body: some View { Rectangle().fill(Palette.border.color).frame(height: Metric.hair) }
}

// ------------------------------------------------------------- icon buttons

/// A square, label-less button for a header or toolbar: Refresh, Open in browser and so on.
/// The tooltip is required, because an icon alone does not say what it does. Its first line
/// is also the accessibility label.
public struct AFIconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    public init(_ symbol: String, help: String, action: @escaping () -> Void) {
        self.symbol = symbol
        self.help = help
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: Metric.controlHeight, height: Metric.controlHeight)
                .contentShape(.rect(cornerRadius: Metric.radiusSmall))
        }
        .buttonStyle(AFIconButtonStyle())
        .help(help)
        .accessibilityLabel(help.components(separatedBy: "\n").first ?? help)
    }
}

/// Quiet at rest, a raised fill on press, never the accent: an icon is never the screen's one
/// primary action.
struct AFIconButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(hovering ? Palette.fg.color : Palette.muted.color)
            .background(configuration.isPressed ? Palette.borderStrong.color : (hovering ? Palette.surfaceHigh.color : .clear),
                        in: .rect(cornerRadius: Metric.radiusSmall))
            .opacity(enabled ? 1 : 0.45)
            .onHover { hovering = $0 }
    }
}

// -------------------------------------------------------------------- tabs

/// A row of tabs drawn in the palette, replacing the system tab bar. The selected tab takes
/// the accent of the window's theme.
public struct AFTabBar<Tab: Hashable>: View {
    public struct Item {
        let tab: Tab
        let title: String
        let symbol: String
        public init(_ tab: Tab, _ title: String, symbol: String) {
            self.tab = tab
            self.title = title
            self.symbol = symbol
        }
    }

    @Environment(\.afTheme) private var theme
    @Binding var selection: Tab
    let items: [Item]

    public init(selection: Binding<Tab>, items: [Item]) {
        self._selection = selection
        self.items = items
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.tab) { item in
                let on = item.tab == selection
                Button {
                    selection = item.tab
                } label: {
                    Label(item.title, systemImage: item.symbol)
                        .font(.system(size: 12, weight: on ? .semibold : .medium))
                        .padding(.horizontal, Metric.pad)
                        .frame(height: Metric.controlHeight)
                        .foregroundStyle(on ? theme.accent.color : Palette.muted.color)
                        .background(on ? Palette.surfaceHigh.color : .clear, in: .rect(cornerRadius: Metric.radiusSmall))
                        .contentShape(.rect(cornerRadius: Metric.radiusSmall))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Palette.surface.color, in: .rect(cornerRadius: Metric.radius))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius).strokeBorder(Palette.border.color))
    }
}
