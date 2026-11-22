import XCTest
import SwiftUI
@testable import StrandDesign

/// Kokka fork: pins the text/fill pairings the Kokka re-skin relies on (design/BRAND.md §1 Contrast), with
/// any alpha composited over its ground first. A dynamic `Color` cannot be read back, so the hexes below
/// mirror `NoopVisualStyle` / `StrandPalette`; a token edit that breaks a pairing must update this file too.
final class KokkaContrastTests: XCTestCase {

    private func luminance(_ hex: String) -> Double {
        let c = Color.sRGBComponents(hex: hex)
        func lin(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
    }

    /// Composite an 8-digit RRGGBBAA hex over an opaque ground, returning an opaque 6-digit hex.
    private func over(_ fg: String, _ bg: String) -> String {
        let f = Color.sRGBComponents(hex: fg), b = Color.sRGBComponents(hex: bg)
        func mix(_ x: Double, _ y: Double) -> Int { Int((x * f.a + y * (1 - f.a)) * 255 + 0.5) }
        return String(format: "#%02X%02X%02X", mix(f.r, b.r), mix(f.g, b.g), mix(f.b, b.b))
    }

    private func contrast(_ a: String, _ b: String) -> Double {
        let (hi, lo) = { (x: Double, y: Double) in x > y ? (x, y) : (y, x) }(luminance(a), luminance(b))
        return (hi + 0.05) / (lo + 0.05)
    }

    private func assertPair(_ fg: String, on bg: String, atLeast min: Double, _ what: String,
                            file: StaticString = #filePath, line: UInt = #line) {
        let ratio = contrast(over(fg, bg), bg)
        XCTAssertGreaterThanOrEqual(ratio, min, "\(what): \(fg) on \(bg) is \(String(format: "%.2f", ratio)):1",
                                    file: file, line: line)
    }

    func testBrandDocumentedRatiosReproduce() {
        XCTAssertEqual(contrast("#FFFFFF", "#1E2F3A"), 13.79, accuracy: 0.02)
        XCTAssertEqual(contrast("#374151", "#FFFFFF"), 10.31, accuracy: 0.02)
        XCTAssertEqual(contrast("#81CCFB", "#FFFFFF"), 1.76, accuracy: 0.02)
    }

    /// The fork's midnight-blue ground (#191970) replaces brand-darker; its headline ratios, pinned.
    func testMidnightGroundRatiosReproduce() {
        XCTAssertEqual(contrast("#81CCFB", "#191970"), 8.46, accuracy: 0.02)   // primary ink on canvas
        XCTAssertEqual(contrast("#FFFFFF", "#191970"), 14.85, accuracy: 0.02)
        XCTAssertEqual(contrast("#191970", "#FFFFFF"), 14.85, accuracy: 0.02)  // light-mode anchors
    }

    func testLightTextOnLightGround() {
        for ground in ["#FFFFFF", "#F9FAFB"] {                                   // canvas/surface, inset
            assertPair("#365669", on: ground, atLeast: 4.5, "primaryText (ink-heading)")
            assertPair("#374151", on: ground, atLeast: 4.5, "secondaryText (ink-body)")
            assertPair("#6B7280", on: ground, atLeast: 4.5, "tertiaryText (ink-muted)")
            assertPair("#191970", on: ground, atLeast: 4.5, "midnight anchor (recovery100/strain100/tipCore)")
        }
    }

    /// Dark grounds: canvas, surface, surfaceTop, surfaceBottom, inset, and the hero fill (191970CC) composited
    /// over the lightest card it can sit on. Every dark text tier is held to 4.5:1 on every one of them.
    func testDarkTextOnDarkGround() {
        let hero = over("191970CC", "#33338C")
        for ground in ["#191970", "#2D2D83", "#33338C", "#1F1F79", "#0C0C66", hero] {
            assertPair("#81CCFB", on: ground, atLeast: 4.5, "primaryText (brand-light)")
            assertPair("#77BAED", on: ground, atLeast: 4.5, "secondaryText (dimmed brand-light)")
            assertPair("#71B1E6", on: ground, atLeast: 4.5, "tertiaryText (muted brand-light)")
        }
    }

    /// The dark text tiers must stay ordered, or secondary/muted stop reading as quieter than headings.
    func testDarkTextTiersAreOrdered() {
        for ground in ["#191970", "#2D2D83", "#33338C"] {
            XCTAssertGreaterThan(contrast("#81CCFB", ground), contrast("#77BAED", ground))
            XCTAssertGreaterThan(contrast("#77BAED", ground), contrast("#71B1E6", ground))
        }
    }

    /// The dark surface layers keep a visible step from the canvas (same steps the #1E2F3A ramp had).
    func testDarkSurfaceLayersStepFromCanvas() {
        XCTAssertEqual(contrast("#2D2D83", "#191970"), 1.28, accuracy: 0.02)    // surface
        XCTAssertEqual(contrast("#33338C", "#191970"), 1.41, accuracy: 0.02)    // surfaceTop
        XCTAssertEqual(contrast("#1F1F79", "#191970"), 1.08, accuracy: 0.02)    // surfaceBottom
        XCTAssertEqual(contrast("#0C0C66", "#191970"), 1.12, accuracy: 0.02)    // inset
    }

    /// Accent fills carry white labels (e.g. the onboarding primary button), never brand-light: the dark
    /// accent is brand-mid, and brand-light on it would be 2.05. White on brand-mid is 3.60 (bold only).
    func testWhiteLabelsOnAccentFills() {
        assertPair("#FFFFFF", on: "#588DAD", atLeast: 3.0, "white on accent (bold labels only)")
        assertPair("#FFFFFF", on: "#365669", atLeast: 4.5, "white on pressed accent")
        assertPair("#588DAD", on: "#191970", atLeast: 3.0, "accent fill on the midnight canvas (UI boundary)")
    }

    /// `goldDeepText` flips to midnight in dark, where `gold` is brand-light.
    func testGoldFillLabels() {
        assertPair("#FFFFFF", on: "#588DAD", atLeast: 3.0, "goldDeepText on gold (light)")
        assertPair("#191970", on: "#81CCFB", atLeast: 4.5, "goldDeepText on gold (dark)")
    }

    func testStatusColoursAreVisibleMarks() {
        for s in ["#16A34A", "#BE8700", "#EF4444"] { assertPair(s, on: "#FFFFFF", atLeast: 2.5, "status (light)") }
        for s in ["#22C55E", "#E0A82E", "#F87171"] {
            for ground in ["#191970", "#2D2D83", "#33338C"] { assertPair(s, on: ground, atLeast: 3.0, "status (dark)") }
        }
    }
}
