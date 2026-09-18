import XCTest
import CoreText
@testable import StrandDesign

/// Kokka fork: the heading serif must actually resolve. `Font.custom` silently falls back to the system
/// face on an unknown name, so a wrong family name or a missing resource would ship with no error.
final class KokkaTypographyTests: XCTestCase {

    func testPlayfairIsBundledAndRegisters() {
        XCTAssertNotNil(Bundle.module.url(forResource: "PlayfairDisplay-Variable", withExtension: "ttf"))
        XCTAssertTrue(StrandFont.serifRegistered)
    }

    func testFamilyNameUsedByStrandFontResolvesToPlayfair() {
        XCTAssertTrue(StrandFont.serifRegistered)
        let font = CTFontCreateWithName("Playfair Display" as CFString, 17, nil)
        XCTAssertEqual(CTFontCopyFamilyName(font) as String, "Playfair Display")
    }
}
