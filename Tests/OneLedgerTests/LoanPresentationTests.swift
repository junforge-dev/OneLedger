import XCTest
@testable import LedgerCore
@testable import OneLedger

final class LoanPresentationTests: XCTestCase {
  private func loan(_ name: String = "张先生") -> Loan {
    Loan(owner: UUID(), person: name, direction: .lent, principal: 120000,
      annualRate: 12, months: 12, method: .principal, start: "2026-09-01", firstDue: "2026-10-01")
  }
  func testScopeDistinguishesUnfilteredSinglePersonAndMultipleMatches() {
    let first = loan(), second = loan("张女士")
    // Having only one person in the book is still the all-people scope.
    XCTAssertEqual(LoanWording(search: "", loans: [first]).totalTitle(borrowed: false), "外面共欠我")
    XCTAssertEqual(LoanWording(search: "  ", loans: [first]).totalTitle(borrowed: true), "我共欠别人")
    let single = LoanWording(search: " 张先生 ", loans: [first, first])
    XCTAssertTrue(single.isSinglePerson)
    XCTAssertEqual(single.scope, "张先生")
    XCTAssertEqual(single.totalTitle(borrowed: false), "对方共欠我")
    XCTAssertEqual(single.totalTitle(borrowed: true), "我共欠对方")
    let multiple = LoanWording(search: "张", loans: [first, second])
    XCTAssertFalse(multiple.isSinglePerson)
    XCTAssertEqual(multiple.totalTitle(borrowed: false), "筛选结果共欠我")
    XCTAssertEqual(LoanWording(search: "王", loans: []).scope, "无匹配对象")
  }
  @MainActor func testLoanCacheReusesValuesAndInvalidatesForPaymentCorrectionAndDate() async throws {
    let cache = LoanSnapshotCache()
    var entry = loan()
    let initial = cache.value(for: entry, on: "2026-10-01")
    XCTAssertTrue(initial === cache.value(for: entry, on: "2026-10-01"))
    let nextDay = cache.value(for: entry, on: "2026-10-02")
    XCTAssertFalse(initial === nextDay)
    XCTAssertEqual(nextDay.current?.id, 2) // Due fixed lent installments default to received.
    entry.receipts = [LentReceipt(installment: 1, received: false)]
    let corrected = cache.value(for: entry, on: "2026-10-02")
    XCTAssertEqual(corrected.current?.id, 1)
    entry.payments = [Payment(installment: 1, date: "2026-10-01", principal: 100, interest: 0)]
    let paid = cache.value(for: entry, on: "2026-10-02")
    XCTAssertEqual(paid.current?.principal, 9900)
    XCTAssertFalse(corrected === paid)
    cache.retain([])
    XCTAssertFalse(paid === cache.value(for: entry, on: "2026-10-02"))
  }
  @MainActor func testStoreSnapshotRefreshesAfterLoanEditBackupReplacementAndDate() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    store.currentDay = "2026-10-01"
    var entry = loan(); entry.owner = try XCTUnwrap(store.owner)
    store.ledger.loans = [entry]
    let original = store.loanSnapshot(entry)
    XCTAssertTrue(original === store.loanSnapshot(entry))
    entry.annualRate = 6
    store.ledger.loans = [entry]
    XCTAssertEqual(store.loanSnapshot(entry).current?.interest, 600)
    store.ledger.loans = [original.loan] // Same ID from a restored backup.
    XCTAssertEqual(store.loanSnapshot(original.loan).current?.interest, 1200)
    store.currentDay = "2026-10-02"
    XCTAssertEqual(store.loanSnapshot(original.loan).current?.id, 2)
  }
  func testFutureOnDemandLoanDoesNotAppearPrincipalRepaid() {
    var entry = loan()
    entry.method = .interestOnly; entry.onDemand = true
    let nodes = LoanTimeline.nodes(for: entry, on: "2026-08-01")
    XCTAssertFalse(nodes.contains { $0.title == "本金已还清" })
    XCTAssertTrue(nodes.contains { $0.openEnded })
  }
  func testNewPaymentsOnlyOfferCurrentInstallmentAndEditingRetainsHistory() {
    var entry = loan()
    let snapshot = LoanSnapshot(loan: entry, on: "2026-10-05")
    XCTAssertEqual(LoanPaymentOptions.rows(snapshot: snapshot, editing: false).map(\.number), [2])
    XCTAssertEqual(LoanPaymentOptions.rows(snapshot: snapshot, editing: true).count, 12)
    entry.receipts = [LentReceipt(installment: 1, received: false)]
    let unpaid = LoanSnapshot(loan: entry, on: "2026-10-05")
    XCTAssertEqual(LoanPaymentOptions.rows(snapshot: unpaid, editing: false).map(\.number), [1])
    XCTAssertTrue(LoanPaymentOptions.rows(snapshot: LoanSnapshot(loan: loan(), on: "2028-01-01"), editing: false).isEmpty)
  }
  func testMonthlyCallableLoanOffersOnlyCurrentInterestAndPrincipal() {
    var entry = loan()
    entry.method = .interestOnly; entry.onDemand = true
    entry.annualRate = 0; entry.fixedMonthlyInterest = 1000
    let snapshot = LoanSnapshot(loan: entry, on: "2026-10-05")
    XCTAssertEqual(Set(LoanPaymentOptions.rows(snapshot: snapshot, editing: false).map(\.number)), Set([0, 2]))
  }
  func testBorrowingCategoryAndDueTodayWording() throws {
    let entry = loan()
    XCTAssertEqual(LoanWording(search: "", loans: [entry], category: "个人借入").totalTitle(borrowed: true), "个人借入待还本金")
    let due = try XCTUnwrap(LoanSnapshot(loan: entry, on: "2026-10-01").current)
    XCTAssertEqual(LoanWording.currentAmount(due, borrowed: false, on: "2026-10-01"), "今日待收")
    XCTAssertEqual(LoanWording.currentAmount(due, borrowed: true, on: "2026-10-01"), "今日待还")
  }

  @MainActor func testFutureInterestStartIsIncludedInPersonAndStoreBalances() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    store.currentDay = "2026-10-12"
    var entry = loan(); entry.owner = try XCTUnwrap(store.owner)
    entry.start = "2026-12-01"; entry.firstDue = "2027-01-01"
    XCTAssertTrue(store.update { $0.loans.append(entry) })
    let totals = LoanPersonTotals(snapshots: [store.loanSnapshot(entry)])
    XCTAssertEqual(totals.remainingPrincipal, entry.principal)
    XCTAssertEqual(totals.accruedInterest, 0)
    XCTAssertEqual(totals.paidTotal, 0)
    XCTAssertEqual(totals.scheduledMonth.total, 0)
    let reopened = LedgerStore(directory: folder)
    XCTAssertEqual(reopened.ledger.loans.first?.firstDue, entry.firstDue)
    XCTAssertEqual(reopened.ledger.totals(on: "2026-10-12").lent, entry.principal)
  }

}
