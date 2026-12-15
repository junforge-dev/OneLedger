import XCTest
@testable import LedgerCore

final class OverviewLoanMonthTests: XCTestCase {
  func testSwitchingMonthsScopesSchedulesAndBalancesToTheirCutoff() {
    let owner = UUID()
    let lent = Loan(owner: owner, person: "甲", direction: .lent, principal: 60000, annualRate: 0, months: 2, method: .principal, start: "2026-09-10", firstDue: "2026-10-10")
    let debt = Loan(owner: owner, person: "乙", direction: .borrowed, principal: 80000, annualRate: 0, months: 1, method: .principal, start: "2026-09-10", firstDue: "2026-10-10")
    var later = lent
    later.id = UUID(); later.firstDue = "2026-11-01"; later.start = "2026-10-01"
    func report(_ date: String) -> OverviewLoanMonth {
      OverviewLoanMonth(snapshots: [lent, debt, later].map { LoanSnapshot(loan: $0, on: date) }, on: date, today: "2026-11-02")
    }
    let oct = report("2026-10-31"), nov = report("2026-11-02")
    XCTAssertEqual(oct.receivable.total, 30000)
    XCTAssertEqual(oct.payable.total, 80000) // Fully settled, still part of October's plan.
    XCTAssertEqual(oct.balances.first?.lentPrincipal, 90000)
    XCTAssertEqual(nov.receivable.total, 60000)
    XCTAssertEqual(nov.payable.total, 0)
    XCTAssertEqual(nov.balances.first?.lentPrincipal, 60000)
  }
}
