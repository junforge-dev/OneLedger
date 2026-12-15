import XCTest
@testable import LedgerCore

final class LoanSettlementTests: XCTestCase {
  private func loan(_ direction: LoanDirection, monthly: Bool = false) -> Loan {
    var loan = Loan(owner: UUID(), person: "测试对象", direction: direction, principal: 120_000,
      annualRate: 12, months: 3, method: monthly ? .interestOnly : .principal,
      start: "2026-01-01", firstDue: "2026-02-01")
    loan.onDemand = monthly
    return loan
  }
  func testBothDirectionsAssumeOnlyPastDatedInstallmentsAndTotalsIncludePrincipalAndInterest() {
    for direction in LoanDirection.allCases {
      let loan = loan(direction)
      let due = LoanSnapshot(loan: loan, on: "2026-02-01")
      XCTAssertEqual(due.paidTotal, 0)
      XCTAssertEqual(due.current?.id, 1)
      let past = LoanSnapshot(loan: loan, on: "2026-02-02")
      XCTAssertEqual(past.current?.id, 2)
      XCTAssertEqual(past.paidPrincipal, 40_000)
      XCTAssertEqual(past.paidInterest, 1_200)
      XCTAssertEqual(past.paidTotal, 41_200)
      XCTAssertTrue(loan.isAssumedPaid(past.schedule[0], on: past.date))
      XCTAssertEqual(loan.isAssumedReceived(past.schedule[0], on: past.date), direction == .lent)
      XCTAssertTrue(LoanSnapshot(loan: loan, on: "2026-04-02").closed)
      XCTAssertTrue(loan.payments.isEmpty, "Defaults remain derived rather than inserted into the actual ledger")
    }
  }
  func testMonthlyOnDemandInterestRollsForwardWithoutAssumingPrincipalReturned() {
    for direction in LoanDirection.allCases {
      let loan = loan(direction, monthly: true)
      let snapshot = LoanSnapshot(loan: loan, on: "2026-10-04")
      XCTAssertEqual(snapshot.paidPrincipal, 0)
      XCTAssertEqual(snapshot.paidInterest, 10_800)
      XCTAssertEqual(snapshot.current?.id, 10)
      XCTAssertEqual(snapshot.current?.date, "2026-11-01")
      XCTAssertEqual(snapshot.balance.principal, loan.principal)
      XCTAssertFalse(snapshot.closed)
      XCTAssertFalse(loan.isAssumedPaid(snapshot.schedule.last!, on: "2027-01-01"))
    }
  }
  func testManualPartialAndFuturePaymentsAndUnreceivedCorrectionsOverrideDefault() throws {
    var loan = loan(.lent, monthly: true)
    loan.payments = [Payment(installment: 1, date: "2026-02-01", principal: 0, interest: 200),
      Payment(installment: 2, date: "2026-06-01", principal: 0, interest: 1_200)]
    loan.receipts = [LentReceipt(installment: 3, received: false, deferredDate: "2026-06-15")]
    try loan.validate()
    let snapshot = LoanSnapshot(loan: loan, on: "2026-05-02")
    XCTAssertEqual(snapshot.paidInterest, 1_400, "One partial plus one unedited past installment, without completing or duplicating manual payments")
    XCTAssertEqual(snapshot.pending.first { $0.id == 1 }?.interest, 1_000)
    XCTAssertEqual(snapshot.pending.first { $0.id == 2 }?.interest, 1_200)
    XCTAssertEqual(snapshot.pending.first { $0.id == 3 }?.date, "2026-06-15")
    XCTAssertEqual(loan.balanceDue(on: snapshot.date).principal, loan.principal)
    let decoded = try JSONDecoder().decode(Loan.self, from: JSONEncoder().encode(loan))
    XCTAssertEqual(LoanSnapshot(loan: decoded, on: snapshot.date).paidTotal, snapshot.paidTotal)
  }
  func testCreditCardSummaryIncludesFeesAndFutureLoanHasNoReturnedPrincipal() {
    var card = loan(.borrowed)
    card.creditCard = CreditCardInstallment(totalFee: 3_000, feeUpfront: true)
    let snapshot = LoanSnapshot(loan: card, on: "2026-02-02")
    XCTAssertEqual(snapshot.paidPrincipal, 40_000)
    XCTAssertEqual(snapshot.paidInterest, 3_000)
    XCTAssertEqual(snapshot.paidTotal, 43_000)
    let summary = CounterpartySummary(person: card.person, loans: [card], date: "2025-12-01")
    XCTAssertEqual(summary.returnedPrincipal, 0)
    XCTAssertEqual(summary.paidTotal, 0)
  }
}
