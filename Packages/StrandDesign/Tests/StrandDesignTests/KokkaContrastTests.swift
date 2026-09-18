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

    func testLightTextOnLightGround() {
        for ground in ["#FFFFFF", "#F9FAFB"] {                                   // canvas/surface, inset
            assertPair("#365669", on: ground, atLeast: 4.5, "primaryText (ink-heading)")
            assertPair("#374151", on: ground, atLeast: 4.5, "secondaryText (ink-body)")
            assertPair("#6B7280", on: ground, atLeast: 4.5, "tertiaryText (ink-muted)")
        }
    }

    func testDarkTextOnDarkGround() {
        for ground in ["#1E2F3A", "#27414F", "#2C4757", "#22353F", "#18262F"] {  // canvas…inset
            assertPair("#FFFFFF", on: ground, atLeast: 4.5, "primaryText (ink-on-dark)")
            assertPair("FFFFFFB3", on: ground, atLeast: 4.5, "secondaryText (white @70%)")
            assertPair("FFFFFF99", on: ground, atLeast: 3.0, "tertiaryText (white @60%, large/secondary)")
        }
    }

    /// Accent fills carry white labels (e.g. the onboarding primary button). The dark accent is brand-mid,
    /// not brand-light, precisely because white on brand-light is 1.76.
    func testWhiteLabelsOnAccentFills() {
        assertPair("#FFFFFF", on: "#588DAD", atLeast: 3.0, "white on accent (bold labels only)")
        assertPair("#FFFFFF", on: "#365669", atLeast: 4.5, "white on pressed accent")
    }

    /// `goldDeepText` flips to brand-darker in dark, where `gold` is brand-light.
    func testGoldFillLabels() {
        assertPair("#FFFFFF", on: "#588DAD", atLeast: 3.0, "goldDeepText on gold (light)")
        assertPair("#1E2F3A", on: "#81CCFB", atLeast: 4.5, "goldDeepText on gold (dark)")
    }

    func testStatusColoursAreVisibleMarks() {
        for s in ["#16A34A", "#BE8700", "#EF4444"] { assertPair(s, on: "#FFFFFF", atLeast: 2.5, "status (light)") }
        for s in ["#22C55E", "#E0A82E", "#F87171"] { assertPair(s, on: "#27414F", atLeast: 3.0, "status (dark)") }
    }
}
