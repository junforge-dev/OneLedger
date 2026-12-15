import XCTest
@testable import LedgerCore

final class LoanMonthlyCollectionTests: XCTestCase {
  private func loan(firstDue: String = "2026-10-01") -> Loan {
    Loan(owner: UUID(), person: "同一人", direction: .lent, principal: 120_000,
      annualRate: 12, months: 3, method: .principal, start: "2026-09-01", firstDue: firstDue)
  }
  func testEntireMonthIncludesFirstDayAlreadySettledAndLaterInstallment() {
    let first = loan(), later = loan(firstDue: "2026-10-15")
    let before = LoanMonthlyCollection(snapshots: [first, later].map { LoanSnapshot(loan: $0, on: "2026-10-01") }, month: "2026-10")
    let after = LoanMonthlyCollection(snapshots: [first, later].map { LoanSnapshot(loan: $0, on: "2026-10-05") }, month: "2026-10")
    XCTAssertEqual(before.total, 82_400)
    XCTAssertEqual(after.total, before.total)
    XCTAssertEqual(after.principal, 80_000)
    XCTAssertEqual(after.interest, 2_400)
    XCTAssertEqual(after.paid, 41_200)
    XCTAssertEqual(after.remaining, 41_200)
    let end = LoanMonthlyCollection(snapshots: [first, later].map { LoanSnapshot(loan: $0, on: "2026-10-31") }, month: "2026-10")
    XCTAssertEqual(end.total, 82_400)
    XCTAssertEqual(end.paid, 82_400)
    XCTAssertEqual(end.remaining, 0)
  }
  func testPartialPrepaidAndFuturePaymentsDoNotChangeMonthlyObligation() {
    var first = loan()
    first.payments = [Payment(installment: 1, date: "2026-09-30", principal: 10_000, interest: 200),
                      Payment(installment: 1, date: "2026-10-20", principal: 30_000, interest: 1_000)]
    let month = LoanMonthlyCollection(snapshots: [LoanSnapshot(loan: first, on: "2026-10-05")], month: "2026-10")
    XCTAssertEqual(month.total, 41_200)
    XCTAssertEqual(month.paid, 10_200)
    XCTAssertEqual(month.remaining, 31_000)
  }
  func testDeferralMovesObligationAndCallablePrincipalIsNotMonthlyPayment() {
    var deferred = loan()
    deferred.receipts = [LentReceipt(installment: 1, received: false, deferredDate: "2026-11-05")]
    var monthly = loan(); monthly.method = .interestOnly; monthly.onDemand = true
    monthly.annualRate = 0; monthly.fixedMonthlyInterest = 2_000
    var callable = loan(); callable.method = .lumpSum; callable.onDemand = true
    var borrowed = loan(); borrowed.direction = .borrowed
    let snapshots = [deferred, monthly, callable, borrowed].map { LoanSnapshot(loan: $0, on: "2026-10-05") }
    let october = LoanMonthlyCollection(snapshots: snapshots, month: "2026-10")
    XCTAssertEqual(october.total, 2_000)
    XCTAssertEqual(october.paid, 0)
    XCTAssertEqual(october.remaining, 2_000)
    XCTAssertEqual(LoanMonthlyCollection(snapshots: snapshots, month: "2026-11").total, 84_000)
  }
  func testMarkedUnpaidFinalInstallmentAndClosedContractRemainInMonthlyTotal() {
    var item = loan(); item.months = 1
    item.receipts = [LentReceipt(installment: 1, received: false)]
    let pending = LoanMonthlyCollection(snapshots: [LoanSnapshot(loan: item, on: "2026-10-05")], month: "2026-10")
    XCTAssertEqual(pending.total, 121_200)
    XCTAssertEqual(pending.paid, 0)
    item.receipts = nil
    let settled = LoanSnapshot(loan: item, on: "2026-10-05")
    XCTAssertTrue(settled.closed)
    let planRows = LoanMonthlyCollection.scheduledItems(snapshots: [settled])
    XCTAssertEqual(planRows.count, 1)
    XCTAssertEqual(planRows.first?.total, 121_200)
    XCTAssertEqual(planRows.first?.date, "2026-10-01")
    XCTAssertEqual(LoanMonthlyCollection(snapshots: [settled], month: "2026-10").total, 121_200)
  }
}


extension LoanMonthlyCollectionTests {
  private func monthlyLoan(start: String = "2026-10-04", firstDue: String = "2026-11-04") -> Loan {
    var item = Loan(owner: UUID(), person: "测试联系人", direction: .lent, principal: 15_000_000,
      annualRate: 24, months: 1, method: .interestOnly, start: start, firstDue: firstDue)
    item.onDemand = true
    return item
  }

  func testFirstMonthlyInterestIsIncludedInStartingMonthAlongsideInstallments() {
    let monthly = monthlyLoan()
    let first = Loan(owner: monthly.owner, person: monthly.person, direction: .lent, principal: 5_000_000,
      annualRate: Decimal(string: "18.5")!, months: 36, method: .annuity, start: "2024-03-15", firstDue: "2024-04-15")
    let second = Loan(owner: monthly.owner, person: monthly.person, direction: .lent, principal: 15_000_000,
      annualRate: 15, months: 24, method: .annuity, start: "2026-06-01", firstDue: "2026-07-01")
    var callable = monthly; callable.id = UUID(); callable.method = .lumpSum
    callable.principal = 3_300_000; callable.annualRate = 0
    let snapshots = [monthly, first, second, callable].map { LoanSnapshot(loan: $0, on: "2026-10-05") }
    let october = LoanMonthlyCollection(snapshots: snapshots, month: "2026-10")
    XCTAssertEqual(october.total, 1_209_319)
    XCTAssertEqual(october.principal, 726_352)
    XCTAssertEqual(october.interest, 482_967)
    let scheduled = LoanMonthlyCollection.scheduledItems(snapshots: snapshots)
    XCTAssertEqual(scheduled.filter { $0.collectionMonth == "2026-10" }.reduce(0) { $0 + $1.total }, october.total)
    let firstInterest = scheduled.first { $0.loan == monthly.id && $0.installment == 1 }
    XCTAssertEqual(firstInterest?.date, "2026-11-04", "Reporting must not change the contractual due date")
    XCTAssertEqual(firstInterest?.collectionMonth, "2026-10")
    for day in ["2026-10-04", "2026-10-31", "2026-11-05"] {
      let snapshot = LoanSnapshot(loan: monthly, on: day)
      XCTAssertEqual(LoanMonthlyCollection(snapshots: [snapshot], month: "2026-10").total, 300_000)
      XCTAssertEqual(LoanMonthlyCollection(snapshots: [snapshot], month: "2026-11").total, 300_000)
    }
    XCTAssertEqual(LoanMonthlyCollection(snapshots: [LoanSnapshot(loan: monthly, on: "2026-10-03")], month: "2026-10").total, 300_000, "已登记借出的整月计划不因尚未起息而隐藏")
  }

  func testFixedMonthlyInterestCrossesYearAndProratedFinalPeriodIsCountedOnce() {
    var item = monthlyLoan(start: "2026-12-31", firstDue: "2027-01-31")
    item.annualRate = 0; item.fixedMonthlyInterest = 300_000
    item.payments = [Payment(installment: 0, date: "2027-02-14", principal: item.principal, interest: 0)]
    let snapshot = LoanSnapshot(loan: item, on: "2027-03-01")
    XCTAssertTrue(snapshot.closed)
    XCTAssertEqual(LoanMonthlyCollection(snapshots: [snapshot], month: "2026-12").interest, 300_000)
    XCTAssertEqual(LoanMonthlyCollection(snapshots: [snapshot], month: "2027-01").interest, 150_000)
    XCTAssertEqual(LoanMonthlyCollection(snapshots: [snapshot], month: "2027-02").total, 0)
    let items = LoanMonthlyCollection.scheduledItems(snapshots: [snapshot])
    XCTAssertEqual(items.map(\.collectionMonth), ["2026-12", "2027-01"])
    XCTAssertEqual(items.last?.date, "2027-02-14")
  }
}
