import XCTest
import LedgerCore
@testable import OneLedger

final class CalendarDateInputTests: XCTestCase {
  func testNumericAndChineseDateInputShareOneStrictDate() {
    for input in ["2026-10-04", "2026/10/4", "2026.10.4", "2026年10月4日", " 20261004 "] {
      XCTAssertEqual(CalendarDateInput.parse(input)?.ledgerDay, "2026-10-04")
    }
    XCTAssertEqual(CalendarDateInput.parse("2024-2-29")?.ledgerDay, "2024-02-29")
    for invalid in ["2026-2-29", "2026-13-1", "2026-10-0", "2026-10-32", "2026--10-4", "26-10-4", "2026-10-4abc", "", "0000-1-1"] {
      XCTAssertNil(CalendarDateInput.parse(invalid), invalid)
    }
  }
  func testUpperBoundIncludesTheWholeDayAndRejectsFutureInput() {
    let upper = Day.date("2026-10-04")!.addingTimeInterval(12 * 3600)
    XCTAssertEqual(CalendarDateInput.parse("2026-10-4", upperBound: upper)?.ledgerDay, "2026-10-04")
    XCTAssertNotNil(CalendarDateInput.parse("2026-10-3", upperBound: upper))
    XCTAssertNil(CalendarDateInput.parse("2026-10-5", upperBound: upper))
  }
  func testPaidLabelsDistinguishLoanDirectionsAndCreditCardFees() {
    var loan = Loan(owner: UUID(), person: "测试对象", direction: .lent, principal: 10000,
      annualRate: 12, months: 12, method: .principal, start: "2026-01-01", firstDue: "2026-02-01")
    XCTAssertEqual(LoanWording.paidTitle(loan), "累计已收本息")
    loan.direction = .borrowed
    XCTAssertEqual(LoanWording.paidTitle(loan), "累计已付本息")
    loan.creditCard = CreditCardInstallment(totalFee: 1000)
    XCTAssertEqual(LoanWording.paidTitle(loan), "累计已付本金及手续费")
  }
}
