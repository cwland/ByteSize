import XCTest
@testable import ByteSizeKit

/// Typed amounts (Profile › Amount entry › Type it): what the number box reads and shows.
final class AmountTextTests: XCTestCase {
    func testParsesWholeNumbersAndDecimals() {
        XCTAssertEqual(AmountText.parse("100"), 100)
        XCTAssertEqual(AmountText.parse("1.5"), 1.5)
        XCTAssertEqual(AmountText.parse(" 2 "), 2)
        XCTAssertEqual(AmountText.parse("0"), 0)
        XCTAssertEqual(AmountText.parse(".5"), 0.5)
    }

    func testAcceptsACommaAsTheDecimalMark() {
        XCTAssertEqual(AmountText.parse("1,5"), 1.5)
    }

    func testRejectsWhatIsntANumber() {
        XCTAssertNil(AmountText.parse(""))
        XCTAssertNil(AmountText.parse("."))
        XCTAssertNil(AmountText.parse("abc"))
        XCTAssertNil(AmountText.parse("1.2.3"))
        XCTAssertNil(AmountText.parse("-1"))
    }

    func testFormatsWithoutTrailingZerosToThreePlaces() {
        XCTAssertEqual(AmountText.format(100), "100")
        XCTAssertEqual(AmountText.format(1.5), "1.5")
        XCTAssertEqual(AmountText.format(2.375), "2.375")
        XCTAssertEqual(AmountText.format(0.33333), "0.333")
        XCTAssertEqual(AmountText.format(2.37500001), "2.375")
        XCTAssertEqual(AmountText.format(0), "0")
    }
}
