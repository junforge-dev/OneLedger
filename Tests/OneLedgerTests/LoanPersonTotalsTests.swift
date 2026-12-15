import XCTest
import LedgerCore
@testable import OneLedger

final class LoanPersonTotalsTests: XCTestCase {
  private func loan(_ direction: LoanDirection) -> Loan {
    Loan(owner: UUID(), person: "同一对象", direction: direction, principal: 120_000,
      annualRate: 12, months: 3, method: .principal, start: "2026-01-01", firstDue: "2026-02-01")
  }

  func testPersonTotalsKeepClosedHistoryAndSeparateInterestFromReturnedPrincipal() {
    for direction in LoanDirection.allCases {
      let active = LoanSnapshot(loan: loan(direction), on: "2026-02-02")
      var closedLoan = loan(direction)
      closedLoan.start = "2025-01-01"; closedLoan.firstDue = "2025-02-01"
      let closed = LoanSnapshot(loan: closedLoan, on: active.date)
      XCTAssertTrue(closed.closed)
      let summary = LoanPersonTotals(snapshots: [active, closed])
      XCTAssertEqual(summary.count, 2)
      XCTAssertEqual(summary.paidTotal, 163_600)
      XCTAssertEqual(summary.paidInterest, 3_600)
      XCTAssertEqual(summary.remainingPrincipal, 80_000)
      XCTAssertEqual(summary.unpaidInterest, 0)
    }
  }

  func testPartialPaymentAndOnDemandPrincipalAreNotMistakenForFullyReturnedMoney() {
    var partial = loan(.lent)
    partial.payments = [Payment(installment: 1, date: "2026-02-01", principal: 10_000, interest: 200)]
    var callable = loan(.lent)
    callable.onDemand = true; callable.method = .interestOnly
    let summary = LoanPersonTotals(snapshots: [partial, callable].map { LoanSnapshot(loan: $0, on: "2026-02-02") })
    XCTAssertEqual(summary.paidTotal, 11_400)
    XCTAssertEqual(summary.paidInterest, 1_400)
    XCTAssertEqual(summary.remainingPrincipal, 230_000)
  }

  func testFutureContractsAndFeesHaveExplicitSummarySemantics() {
    var card = loan(.borrowed)
    card.creditCard = CreditCardInstallment(totalFee: 3_000, feeUpfront: true)
    let summary = LoanPersonTotals(snapshots: [LoanSnapshot(loan: card, on: "2026-02-02")])
    XCTAssertTrue(summary.includesFees)
    XCTAssertEqual(summary.paidInterest, 3_000)
    XCTAssertEqual(summary.remainingPrincipal, 80_000)
    let future = LoanPersonTotals(snapshots: [LoanSnapshot(loan: card, on: "2025-12-01")])
    XCTAssertEqual(future.remainingPrincipal, 0)
    XCTAssertEqual(future.paidTotal, 0)
    XCTAssertEqual(LoanPersonTotals(snapshots: []).unpaidInterest, 0)
  }
  func testFutureInterestIsNotCurrentDebtAndDeferredUnpaidInterestRemainsVisible() {
    var item = loan(.lent)
    let current = LoanSnapshot(loan: item, on: "2026-02-02")
    XCTAssertGreaterThan(current.balance.interest, 0)
    XCTAssertEqual(current.unpaidDueInterest, 0)
    item.receipts = [LentReceipt(installment: 1, received: false, deferredDate: "2026-06-01")]
    let unpaid = LoanSnapshot(loan: item, on: "2026-02-02")
    XCTAssertEqual(unpaid.unpaidDueInterest, 1_200)
    XCTAssertEqual(LoanPersonTotals(snapshots: [unpaid]).unpaidInterest, 1_200)
    item.payments = [Payment(installment: 1, date: "2026-02-01", principal: 0, interest: 200)]
    XCTAssertEqual(LoanSnapshot(loan: item, on: "2026-02-02").unpaidDueInterest, 1_000)
    XCTAssertEqual(LoanSnapshot(loan: item, on: "2025-12-01").unpaidDueInterest, 0)
  }

  func testPersonAccruedInterestIncludesPartialCurrentPeriodWithoutFutureInterest() {
    let item = loan(.lent)
    let snapshot = LoanSnapshot(loan: item, on: "2026-02-15")
    let totals = LoanPersonTotals(snapshots: [snapshot])
    XCTAssertEqual(totals.remainingPrincipal, 80_000)
    XCTAssertEqual(totals.accruedInterest, 400)
    XCTAssertEqual(totals.unpaidInterest, 0)
    var ledger = Ledger(); ledger.loans = [item]
    let counterparty = ledger.counterpartyBalances(owner: item.owner, on: snapshot.date).first
    XCTAssertEqual(counterparty?.receivable, totals.remainingPrincipal + totals.accruedInterest)
  }

  func testMonthlyCollectionCombinesContractsWithoutCallablePrincipalOrAlreadyPaidAmounts() {
    var installment = loan(.lent)
    installment.payments = [Payment(installment: 1, date: "2026-02-01", principal: 10_000, interest: 200)]
    var monthly = loan(.lent)
    monthly.method = .interestOnly; monthly.onDemand = true
    monthly.annualRate = 0; monthly.fixedMonthlyInterest = 2_000
    monthly.firstDue = "2026-02-20"
    let snapshots = [installment, monthly].map { LoanSnapshot(loan: $0, on: "2026-02-10") }
    let totals = LoanPersonTotals(snapshots: snapshots)
    XCTAssertEqual(totals.currentMonth.month, "2026-02")
    XCTAssertEqual(totals.currentMonth.principal, 30_000)
    XCTAssertEqual(totals.currentMonth.interest, 3_000)
    XCTAssertEqual(totals.currentMonth.total, 33_000)
    XCTAssertEqual(totals.earlierUnpaid, 0)
    XCTAssertEqual(totals.currentMonth.items.count, 2)
    let forecast = LoanForecast(snapshots: snapshots, direction: .lent, on: "2026-02-10")
    XCTAssertEqual(forecast.current.total, totals.currentMonth.total)
    XCTAssertEqual(forecast.periods(for: .twelveMonths).first?.total, 33_000)
  }

  func testMonthlyCollectionKeepsEarlierDebtSeparateAndRespectsDeferralsAndDefaults() {
    var older = loan(.lent)
    older.start = "2025-12-01"; older.firstDue = "2026-01-01"
    older.receipts = [LentReceipt(installment: 1, received: false)]
    var deferred = loan(.lent)
    deferred.receipts = [LentReceipt(installment: 1, received: false, deferredDate: "2026-03-10")]
    let paidByDefault = loan(.lent)
    let totals = LoanPersonTotals(snapshots: [older, deferred, paidByDefault].map { LoanSnapshot(loan: $0, on: "2026-02-10") })
    XCTAssertEqual(totals.currentMonth.total, 0)
    XCTAssertEqual(totals.earlierUnpaid, 41_200)
    XCTAssertEqual(LoanPersonTotals(snapshots: []).currentMonth.total, 0)
    let future = LoanPersonTotals(snapshots: [LoanSnapshot(loan: paidByDefault, on: "2025-12-01")])
    XCTAssertEqual(future.currentMonth.total, 0)
  }

}


extension LoanPersonTotalsTests {
  func testEarnedInterestCombinesReceivedAndAccruedAndRetainsClosedHistory() {
    var active = loan(.lent)
    var closed = loan(.lent)
    closed.start = "2025-01-01"; closed.firstDue = "2025-02-01"
    var future = loan(.lent)
    future.start = "2027-01-01"; future.firstDue = "2027-02-01"
    func totals() -> LoanPersonTotals {
      LoanPersonTotals(snapshots: [active, closed, future].map { LoanSnapshot(loan: $0, on: "2026-02-15") })
    }
    XCTAssertEqual(totals().paidInterest, 3_600)
    XCTAssertEqual(totals().accruedInterest, 400)
    XCTAssertEqual(totals().earnedInterest, 4_000)
    active.payments = [Payment(installment: 1, date: "2026-02-01", principal: 40_000, interest: 200)]
    XCTAssertEqual(totals().paidInterest, 2_600)
    XCTAssertEqual(totals().accruedInterest, 1_400)
    XCTAssertEqual(totals().earnedInterest, 4_000, "Uncollected interest is earned only once")
    XCTAssertEqual(LoanPersonTotals(snapshots: []).earnedInterest, 0)
  }
}

extension LoanPersonTotalsTests {
  func testPersonMonthlyHeaderIncludesBothStagesAndOtherContractsOnce() {
    let owner = UUID()
    var staged = Loan(owner: owner, person: "测试甲", direction: .lent, principal: 120_000,
      annualRate: 24, months: 5, method: .principal, start: "2026-11-01", firstDue: "2026-12-01")
    staged.introductoryInterest = IntroductoryInterest(months: 2, annualRate: 12)
    var callable = Loan(owner: owner, person: " 测试甲 ", direction: .lent, principal: 120_000,
      annualRate: 0, months: 1, method: .interestOnly, start: "2026-11-01", firstDue: "2026-12-01")
    callable.onDemand = true; callable.fixedMonthlyInterest = 2000
    var archived = staged; archived.id = UUID(); archived.archivedOn = "2026-11-01"
    for (date, principal, interest): (String, Int64, Int64) in [
      ("2026-12-01", 0, 3200), ("2026-12-15", 0, 3200),
      ("2027-01-15", 0, 3200), ("2027-02-01", 40000, 4400), ("2027-02-15", 40000, 4400)] {
      let snapshots = [staged, callable, archived].map { LoanSnapshot(loan: $0, on: date) }
      let totals = LoanPersonTotals(snapshots: snapshots)
      XCTAssertEqual(totals.scheduledMonth.principal, principal)
      XCTAssertEqual(totals.scheduledMonth.interest, interest)
      XCTAssertEqual(totals.scheduledMonth.total, principal + interest)
      let items = LoanMonthlyCollection.scheduledItems(snapshots: snapshots).filter { $0.collectionMonth == totals.currentMonth.month }
      XCTAssertEqual(LoanDueGroup.grouping(items).count, 1)
      XCTAssertEqual(LoanDueGroup.grouping(items).first?.total, totals.scheduledMonth.total)
    }
  }
}

extension LoanPersonTotalsTests {
  func testBorrowedPersonCombinesNamedLoansAndPersonalBorrowingsWithoutArchivedDebt() {
    var first = loan(.borrowed); first.borrowingName = "闪电贷"
    var second = loan(.borrowed); second.borrowingName = "周转借款"; second.personalBorrowing = true
    second.firstDue = "2026-02-20"
    var archived = first; archived.id = UUID(); archived.archivedOn = "2026-02-01"
    let summary = LoanPersonTotals(snapshots: [first, second, archived].map { LoanSnapshot(loan: $0, on: "2026-02-10") })
    XCTAssertEqual(summary.originalPrincipal, 240_000)
    XCTAssertEqual(summary.remainingPrincipal, 200_000)
    XCTAssertEqual(summary.paidTotal, 41_200)
    XCTAssertEqual(summary.scheduledMonth.principal, 80_000)
    XCTAssertEqual(summary.scheduledMonth.interest, 2_400)
    XCTAssertEqual(summary.scheduledMonth.total, 82_400)
    XCTAssertEqual(summary.archivedCount, 1)
  }
}


extension LoanPersonTotalsTests {
  @MainActor func testBorrowingCategoryKeepsPersonTotalsAndMonthlyPlansSeparate() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let owner = try XCTUnwrap(store.owner)
    store.currentDay = "2026-10-21"
    var bank = Loan(owner: owner, person: "阿光", direction: .borrowed, principal: 30_000_000,
      annualRate: 12, months: 12, method: .interestOnly, start: "2026-10-01", firstDue: "2026-11-01")
    bank.borrowingName = "闪电贷"
    var personal = bank
    personal.id = UUID(); personal.principal = 7_500_000; personal.personalBorrowing = true
    var archived = bank
    archived.id = UUID(); archived.archivedOn = "2026-10-20"
    store.ledger.loans = [bank, personal, archived]
    for (personalOnly, principal, interest) in [(false, Int64(30_000_000), Int64(300_000)), (true, Int64(7_500_000), Int64(75_000))] {
      let page = LoansView(store: store, onlyBorrowed: true, personalOnly: personalOnly)
      let summary = LoanPersonTotals(snapshots: page.personSnapshots)
      XCTAssertEqual(summary.originalPrincipal, principal)
      XCTAssertEqual(summary.remainingPrincipal, principal)
      let history = LoanMonthlyHistory(snapshots: page.personSnapshots, person: "阿光", direction: .borrowed, on: store.currentDay)
      XCTAssertEqual(history.periods(all: true).first { $0.month == "2026-11" }?.total, interest)
    }
  }
}
