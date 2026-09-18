import SwiftUI

// MARK: - NOOP visual foundation
//
// These tokens describe the visual treatment used by NOOP's existing views. They deliberately
// contain no navigation, state, or domain semantics: screens keep their current hierarchy and data
// bindings, while cards, gauges, typography, and chrome share one maintainable source of truth.

public enum NoopVisualStyle {
    // Kokka & Company roles (design/BRAND.md §1). Light = the Kokka light ground (white page, Tailwind
    // grey neutrals, brand-dark headings, brand-mid actions); dark = the brand-darker inverse section.
    // The dark half still matters: watchOS and macOS resolve it (`Palette.swift`, `Color(light:dark:)`).
    public static let canvas = Color(light: "#FFFFFF", dark: "#1E2F3A")         // surface-page / surface-inverse
    public static let surface = Color(light: "#FFFFFF", dark: "#27414F")        // surface-raised
    public static let surfaceTop = Color(light: "#FFFFFF", dark: "#2C4757")
    public static let surfaceBottom = Color(light: "#F9FAFB", dark: "#22353F")
    public static let inset = Color(light: "#F9FAFB", dark: "#18262F")          // surface-sunken

    public static let border = Color(light: "#E5E7EB", dark: "FFFFFF1A")        // line-subtle / line-on-dark
    public static let borderHighlight = Color(light: "#588DAD", dark: "#81CCFB") // line-interactive
    public static let divider = Color(light: "#E5E7EB", dark: "FFFFFF1A")

    public static let primaryText = Color(light: "#365669", dark: "#FFFFFF")    // ink-heading / ink-on-dark
    public static let secondaryText = Color(light: "#374151", dark: "FFFFFFB3") // ink-body / white @70%
    public static let tertiaryText = Color(light: "#6B7280", dark: "FFFFFF99")  // ink-muted / white @60%

    // Kept under the `mint*` names so no call site changes: these are now the Kokka action colours.
    // `mint` is a FILL behind white labels as often as it is a link colour, so dark keeps brand-mid
    // (the brand's on-dark button, white 3.60) rather than brand-light (white on it is 1.76).
    public static let mint = Color(light: "#588DAD", dark: "#588DAD")           // action-default
    public static let mintDeep = Color(light: "#365669", dark: "#365669")       // action-hover (white on it 7.80)
    public static let mintGlow = Color(light: "#365669", dark: "#81CCFB")       // ambient glow / accent-on-dark

    public static let cardRadius: CGFloat = 22
    public static let compactRadius: CGFloat = 16
    public static let pillRadius: CGFloat = 999
    public static let pagePadding: CGFloat = 16
    public static let cardPadding: CGFloat = 16
    public static let itemGap: CGFloat = 12
    public static let sectionGap: CGFloat = 26
}

/// Shared card/panel treatment: a quiet vertical gradient, a top-lit rim, and deep soft elevation.
/// `tint` is intentionally faint so metric identity never turns the whole card into a coloured tile.
public struct NoopPanelSurface: View {
    public var tint: Color?
    public var cornerRadius: CGFloat
    public var elevated: Bool
    public var surfaceOpacity: Double
    @Environment(\.colorScheme) private var scheme

    public init(
        tint: Color? = nil,
        cornerRadius: CGFloat = NoopVisualStyle.cardRadius,
        elevated: Bool = false,
        surfaceOpacity: Double = 1
    ) {
        self.tint = tint
        self.cornerRadius = cornerRadius
        self.elevated = elevated
        self.surfaceOpacity = surfaceOpacity
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        shape
            .fill(
                LinearGradient(
                    colors: [NoopVisualStyle.surfaceTop, NoopVisualStyle.surfaceBottom],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay {
                if let tint {
                    shape.fill(
                        LinearGradient(
                            colors: [tint.opacity(0.055), tint.opacity(0.012), .clear],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
            }
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [NoopVisualStyle.borderHighlight.opacity(0.72), NoopVisualStyle.border.opacity(0.52)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.8
                )
            )
            .shadow(
                color: scheme == .dark ? .black.opacity(elevated ? 0.34 : 0.18) : .black.opacity(0.10),
                radius: elevated ? 18 : 9,
                x: 0,
                y: elevated ? 10 : 5
            )
            .opacity(surfaceOpacity)
    }
}

/// Shared edge-to-edge chrome for sheet and split-view headers. Unlike a card it has no
/// rounded outline or elevation, but it uses the same top-lit surface ramp and divider token.
public struct NoopChromeSurface: View {
    public init() {}

    public var body: some View {
        LinearGradient(
            colors: [NoopVisualStyle.surfaceTop, NoopVisualStyle.surfaceBottom],
            startPoint: .top,
            endPoint: .bottom
        )
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(NoopVisualStyle.divider)
                .frame(height: 0.5)
        }
    }
}

public extension View {
    func noopPanel(
        tint: Color? = nil,
        cornerRadius: CGFloat = NoopVisualStyle.cardRadius,
        elevated: Bool = false,
        surfaceOpacity: Double = 1
    ) -> some View {
        background {
            NoopPanelSurface(
                tint: tint,
                cornerRadius: cornerRadius,
                elevated: elevated,
                surfaceOpacity: surfaceOpacity
            )
        }
    }
}
