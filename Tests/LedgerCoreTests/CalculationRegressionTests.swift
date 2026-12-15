import XCTest
@testable import LedgerCore

final class CalculationRegressionTests: XCTestCase {
  func testStrictDateRoundTripsAndMonthEndAcrossYears() {
    for text in ["", "2026-2-01", "2026-02-1", "2026/02/01", "2026-02-29", "2024-02-30", "0000-01-01", "2026-13-01", "2026-01-00", "2026-01-01x", "２０２６-01-01"] {
      XCTAssertNil(Day.date(text), text)
    }
    for text in ["1999-12-31", "2000-02-29", "2024-02-29", "2026-10-03", "2099-12-31"] {
      XCTAssertEqual(Day.date(text).map(Day.string), text)
    }
    XCTAssertEqual(Day.addMonths("2024-01-31", 1), "2024-02-29")
    XCTAssertEqual(Day.addMonths("2024-01-31", 2), "2024-03-31")
    XCTAssertEqual(Day.addMonths("2026-01-31", -1), "2025-12-31")
    XCTAssertEqual(Day.monthEnd("2000-02"), "2000-02-29")
    XCTAssertEqual(Day.monthEnd("2100-02"), "2100-02-28")
  }
  func testCachedCurrencyMatchesEstablishedFormattingUnderConcurrentUse() {
    let reference = NumberFormatter()
    reference.numberStyle = .currency; reference.currencyCode = "CNY"
    reference.locale = Locale(identifier: "zh_CN")
    reference.minimumFractionDigits = 2; reference.maximumFractionDigits = 2
    let values: [Int64] = [0, 1, -1, 123456, -123456, 100000000000000]
    let expected = values.map { reference.string(from: NSDecimalNumber(decimal: Decimal($0) / 100))! }
    DispatchQueue.concurrentPerform(iterations: 100) { index in
      let item = index % values.count
      XCTAssertEqual(Money.format(values[item]), expected[item])
      XCTAssertEqual(Day.date("2026-10-03").map(Day.string), "2026-10-03")
    }
  }
  func testSnapshotKeepsSchedulePaymentAndBalanceSemantics() {
    for direction in LoanDirection.allCases {
      for method in RepaymentMethod.allCases {
        var loan = Loan(owner: UUID(), person: "测试", direction: direction, principal: 120000,
          annualRate: 12, months: 12, method: method, start: "2026-08-01", firstDue: "2026-09-01")
        if method == .interestOnly || method == .lumpSum { loan.onDemand = true }
        for date in ["2026-07-01", "2026-09-01", "2026-10-03", "2028-01-01"] {
          let snapshot = LoanSnapshot(loan: loan, on: date)
          XCTAssertEqual(snapshot.schedule, loan.schedule(on: date))
          XCTAssertEqual(snapshot.balance.principal, loan.balanceDue(on: date).principal)
          XCTAssertEqual(snapshot.balance.interest, loan.balanceDue(on: date).interest)
          XCTAssertEqual(snapshot.pending.map(\.total), loan.pendingInstallments(on: date).map(\.total))
          XCTAssertEqual(snapshot.closed, snapshot.pending.isEmpty)
        }
      }
    }
  }
}
