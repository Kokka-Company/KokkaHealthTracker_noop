import XCTest
import SwiftUI
@testable import StrandDesign

/// Kokka fork: the K mark is parsed from the brand's own SVG path data, so a parser slip would silently
/// draw a wrong or partial K. Its bounds must fill the source viewBox (1427 × 1462) the way the artwork does.
final class KokkaBrandMarkTests: XCTestCase {

    func testParsedKFillsItsViewBox() {
        let b = KokkaKMark.unitPath.boundingRect
        XCTAssertFalse(b.isEmpty)
        XCTAssertGreaterThanOrEqual(b.minX, -1); XCTAssertGreaterThanOrEqual(b.minY, -1)
        XCTAssertLessThanOrEqual(b.maxX, 1428); XCTAssertLessThanOrEqual(b.maxY, 1463)
        // The artwork runs edge to edge; a truncated parse would leave most of the box empty.
        XCTAssertGreaterThan(b.width, 1427 * 0.95)
        XCTAssertGreaterThan(b.height, 1462 * 0.95)
    }

    func testShapeAspectFitsIntoAnyRect() {
        let r = KokkaKMark().path(in: CGRect(x: 0, y: 0, width: 200, height: 100)).boundingRect
        XCTAssertLessThanOrEqual(r.height, 100.5)
        XCTAssertEqual(r.midX, 100, accuracy: 3)
    }

    /// Visual check, off by default: `KOKKA_RENDER_DIR=/some/dir swift test` writes PNGs to compare by eye.
    @MainActor
    func testRenderForVisualCheck() throws {
        guard let dir = ProcessInfo.processInfo.environment["KOKKA_RENDER_DIR"] else { throw XCTSkip("no KOKKA_RENDER_DIR") }
        for (name, view) in [("brandmark-120", AnyView(BrandMark(size: 120))),
                             ("brandmark-22", AnyView(BrandMark(size: 22))),
                             ("lockup", AnyView(KokkaLockup().padding().background(Color.white)))] {
            let r = ImageRenderer(content: view.environment(\.colorScheme, .light))
            r.scale = 4
            guard let cg = r.cgImage else { XCTFail("render \(name)"); continue }
            let url = URL(fileURLWithPath: dir).appendingPathComponent("\(name).png")
            let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
            CGImageDestinationAddImage(dest, cg, nil)
            XCTAssertTrue(CGImageDestinationFinalize(dest))
        }
    }
}
