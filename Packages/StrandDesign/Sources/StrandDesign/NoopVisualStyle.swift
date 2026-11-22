import SwiftUI

// MARK: - NOOP visual foundation
//
// These tokens describe the visual treatment used by NOOP's existing views. They deliberately
// contain no navigation, state, or domain semantics: screens keep their current hierarchy and data
// bindings, while cards, gauges, typography, and chrome share one maintainable source of truth.

public enum NoopVisualStyle {
    // Kokka & Company roles (design/BRAND.md §1). Light = the Kokka light ground (white page, Tailwind
    // grey neutrals, brand-dark headings, brand-mid actions); dark = a midnight-blue (#191970) ground with
    // brand-light (#81CCFB) ink — a deliberate fork deviation from the brand-darker (#1E2F3A) inverse. The
    // dark surface layers keep the old ramp's contrast steps against the canvas at hue 240° and constant
    // OKLCH chroma, so they read as one midnight family; pairings are pinned by KokkaContrastTests.
    // The dark half still matters: watchOS and macOS resolve it (`Palette.swift`, `Color(light:dark:)`).
    public static let canvas = Color(light: "#FFFFFF", dark: "#191970")         // surface-page / midnight blue
    public static let surface = Color(light: "#FFFFFF", dark: "#2D2D83")        // surface-raised (1.28:1 vs canvas)
    public static let surfaceTop = Color(light: "#FFFFFF", dark: "#33338C")    // 1.41:1 vs canvas
    public static let surfaceBottom = Color(light: "#F9FAFB", dark: "#1F1F79")
    public static let inset = Color(light: "#F9FAFB", dark: "#0C0C66")          // surface-sunken

    public static let border = Color(light: "#E5E7EB", dark: "FFFFFF1A")        // line-subtle / line-on-dark
    public static let borderHighlight = Color(light: "#588DAD", dark: "#81CCFB") // line-interactive
    public static let divider = Color(light: "#E5E7EB", dark: "FFFFFF1A")

    public static let primaryText = Color(light: "#365669", dark: "#81CCFB")    // ink-heading / brand-light (8.46 on canvas)
    public static let secondaryText = Color(light: "#374151", dark: "#77BAED")  // ink-body / brand-light 90% toward canvas
    public static let tertiaryText = Color(light: "#6B7280", dark: "#71B1E6")  // ink-muted / brand-light 85% toward canvas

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
