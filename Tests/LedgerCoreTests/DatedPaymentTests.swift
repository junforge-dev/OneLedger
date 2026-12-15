import XCTest
@testable import LedgerCore

final class DatedPaymentTests: XCTestCase {
  private func contract(_ direction: LoanDirection) -> Loan {
    Loan(owner: UUID(), person: "甲", direction: direction, principal: 3_650_000, annualRate: 10,
      months: 1, method: .lumpSum, start: "2026-01-01", firstDue: "2026-03-01")
  }

  func testPartialThenFullRepaymentUsesActualDatesAndNoDuplicateAtMaturity() throws {
    for direction in LoanDirection.allCases {
      var loan = contract(direction)
      let today = "2026-02-10"
      let first = Payment(installment: 1, date: "2026-01-11", principal: 1_825_000, interest: 10_000)
      try loan.recordDatedPayment(first, today: today)
      let mid = LoanSnapshot(loan: loan, on: today)
      XCTAssertEqual(mid.balance.principal, 1_825_000)
      XCTAssertEqual(mid.current?.interest, 24_500)
      XCTAssertEqual(mid.current?.date, loan.firstDue)
      let due = LoanMonthlyCollection(snapshots: [mid], month: "2026-03", direction: direction)
      XCTAssertEqual(due.total, 1_849_500)
      XCTAssertEqual(due.paid, 0)
      let payoff = try loan.datedPayoff(on: today, today: today)
      XCTAssertEqual(payoff.interest, 15_000)
      try loan.recordDatedPayment(payoff, today: today)
      XCTAssertEqual(loan.firstDue, "2026-03-01")
      let end = LoanSnapshot(loan: loan, on: today)
      XCTAssertTrue(end.closed)
      XCTAssertEqual(end.paidInterest, 25_000)
      XCTAssertEqual(end.paidTotal, 3_675_000)
      XCTAssertEqual(LoanSnapshot(loan: loan, on: "2026-01-10").schedule.first?.interest, 59_000)
      XCTAssertEqual(LoanSnapshot(loan: loan, on: "2026-01-31").current?.total, due.total)
      let history = LoanMonthlyHistory(snapshots: [end], person: loan.person, direction: direction, on: today)
      XCTAssertEqual(history.periods(all: true).map(\.total), [1_835_000, 1_840_000])
      for (month, value) in [("2026-01", 1_835_000), ("2026-02", 1_840_000), ("2026-03", 0)] {
        let summary = LoanMonthlyCollection(snapshots: [end], month: month, direction: direction)
        let items = LoanMonthlyCollection.scheduledItems(snapshots: [end], direction: direction, in: month)
        XCTAssertEqual(summary.total, Int64(value))
        XCTAssertEqual(summary.paid, summary.total)
        XCTAssertEqual(items.reduce(Int64(0)) { $0 + $1.total }, summary.total)
      }
      XCTAssertThrowsError(try loan.recordDatedPayment(payoff, today: today))
    }
  }

  func testFixedInterestRemainsDueAfterPrincipalPaid() throws {
    var loan = contract(.borrowed)
    loan.personalBorrowing = true
    loan.annualRate = 0
    loan.agreedInterest = 8000
    let today = "2026-01-15"
    var transfer = try loan.datedPayoff(on: today, today: today)
    XCTAssertEqual(transfer.interest, 8000)
    transfer.interest = 0
    try loan.recordDatedPayment(transfer, today: today)
    XCTAssertEqual(loan.currentInstallment(on: today)?.date, loan.firstDue)
    XCTAssertEqual(loan.currentInstallment(on: today)?.total, 8000)
    let late = try loan.datedPayoff(on: "2026-03-10", today: "2026-03-10")
    try loan.recordDatedPayment(late, today: "2026-03-10")
    XCTAssertTrue(LoanSnapshot(loan: loan, on: "2026-03-10").closed)
  }

  func testRejectInvalidDatesAmountsAndClosedContractsAtomically() throws {
    var loan = contract(.lent)
    let today = "2026-02-10"
    for day in ["2025-12-31", "2026-02-11", "invalid"] {
      XCTAssertThrowsError(try loan.datedPayoff(on: day, today: today))
    }
    for (p, i) in [(0, 0), (3_650_001, 0), (0, 40_001), (-1, 1)] {
      let payment = Payment(installment: 1, date: today, principal: Int64(p), interest: Int64(i))
      XCTAssertThrowsError(try loan.recordDatedPayment(payment, today: today))
      XCTAssertTrue(loan.payments.isEmpty)
    }
    XCTAssertThrowsError(try loan.datedPayoff(on: today, today: "2026-03-02"))
    loan.archivedOn = today
    XCTAssertThrowsError(try loan.datedPayoff(on: today, today: today))
    loan.archivedOn = nil
    loan.onDemand = true
    XCTAssertThrowsError(try loan.datedPayoff(on: today, today: today))
  }
}
