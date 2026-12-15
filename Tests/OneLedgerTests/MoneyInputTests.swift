import XCTest
import LedgerCore
@testable import OneLedger

final class MoneyInputTests: XCTestCase {
  func testWanDisplayMarksApproximationAndPreservesSign() {
    for (input, label) in [("10000", "1 万元"), ("150,000", "15 万元"), ("12345.67", "≈1.23 万元"),
      ("215612.81", "≈21.56 万元"), ("15050", "≈1.51 万元"), ("15000", "1.5 万元"),
      ("−￥25，000.10", "≈-2.5 万元"), ("1000000000000", "100000000 万元")] {
      XCTAssertEqual(MoneyInput.wanLabel(input), label)
      XCTAssertEqual(MoneyInput.wanLabel(MoneyInput.grouped(input)), label)
    }
    for value in ["", "-", "9999.99", "-9999.99", "10000.", "10000.001", "12345万", "1000000000001"] {
      XCTAssertNil(MoneyInput.wanLabel(value))
    }
  }

  func testGroupingPreservesExactCentsAndFractionalZeros() {
    for (input, expected) in [("1234567.80", "1,234,567.80"), ("-1234567.05", "-1,234,567.05"),
      ("999", "999"), ("0.00", "0.00"), ("1000000000000", "1,000,000,000,000"),
      ("￥1，234，567.80", "1,234,567.80")] {
      XCTAssertEqual(MoneyInput.grouped(input), expected)
      XCTAssertEqual(Money.parse(MoneyInput.grouped(input)), Money.parse(input))
      XCTAssertEqual(Money.parse(MoneyInput.editable(expected)), Money.parse(input))
    }
  }
  func testBlankIntermediateAndInvalidInputIsNeverRoundedIntoAValidAmount() {
    XCTAssertEqual(MoneyInput.grouped(""), "")
    XCTAssertEqual(MoneyInput.grouped("-"), "-")
    XCTAssertEqual(MoneyInput.grouped("1234."), "1,234.")
    for input in ["1234.567", "12a34", "1.2.3", "1234e2"] {
      XCTAssertEqual(MoneyInput.grouped(input), input)
      XCTAssertNil(Money.parse(MoneyInput.grouped(input)))
    }
  }
}
