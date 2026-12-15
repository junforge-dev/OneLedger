import XCTest
@testable import LedgerCore
@testable import OneLedger

final class LoanRecordStatusTests: XCTestCase {
  func testFilterSeparatesContractsButKeepsFullMonthForContact() {
    for direction in LoanDirection.allCases {
      let active = Loan(owner: UUID(), person: "甲", direction: direction, principal: 20_000_000,
        annualRate: 0, months: 1, method: .lumpSum, start: "2026-11-14", firstDue: "2026-12-14")
      var settled = active
      settled.id = UUID()
      settled.firstDue = "2026-12-02"
      var archived = active
      archived.id = UUID()
      archived.archivedOn = "2026-12-01"
      let rows = [active, settled, archived].map { LoanSnapshot(loan: $0, on: "2026-12-13") }
      let current = LoanPersonTotals(snapshots: rows, status: .active)
      XCTAssertEqual(current.count, 1)
      XCTAssertEqual(current.remainingPrincipal, active.principal)
      XCTAssertEqual(current.originalPrincipal, active.principal)
      XCTAssertEqual(current.scheduledMonth.total, active.principal + settled.principal)
      XCTAssertEqual(current.scheduledMonth.paid, settled.principal)
      XCTAssertEqual(LoanPersonTotals(snapshots: rows, status: .settled).paidTotal, settled.principal)
      XCTAssertEqual(LoanPersonTotals(snapshots: rows, status: .archived).remainingPrincipal, 0)
    }
  }

  @MainActor func testEarlyPayoffPersistsAndPreservesOriginalContract() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let today = "2026-12-13"
    store.currentDay = today
    var loan = Loan(owner: try XCTUnwrap(store.owner), person: "甲", direction: .borrowed, principal: 20_000_000,
      annualRate: 0, months: 1, method: .lumpSum, start: "2026-11-14", firstDue: "2026-12-14")
    loan.personalBorrowing = true
    try store.performUpdate { $0.loans.append(loan) }
    XCTAssertEqual(LoanRecordStatus(store.loanSnapshot(loan)), .active)
    let payment = try loan.datedPayoff(on: today, today: today)
    try store.performUpdate { try $0.loans[0].recordDatedPayment(payment, today: today) }
    XCTAssertEqual(LoanRecordStatus(store.loanSnapshot(store.loans[0])), .settled)
    let reopened = LedgerStore(directory: folder)
    reopened.currentDay = today
    let saved = try XCTUnwrap(reopened.loans.first)
    XCTAssertEqual(saved.firstDue, loan.firstDue)
    XCTAssertEqual(saved.payments, [payment])
    XCTAssertEqual(LoanRecordStatus(reopened.loanSnapshot(saved)), .settled)
    XCTAssertEqual(reopened.loanSnapshot(saved).balance.principal, 0)
    try LedgerBackup.capture(reopened.ledger, folder: folder).validate()
  }

  func testStatusTransitionsAndReopen() throws {
    var loan = Loan(owner: UUID(), person: "甲", direction: .borrowed, principal: 20_000_000,
      annualRate: 0, months: 1, method: .lumpSum, start: "2026-11-14", firstDue: "2026-12-14")
    loan.personalBorrowing = true
    func status(_ date: String) -> LoanRecordStatus { LoanRecordStatus(LoanSnapshot(loan: loan, on: date)) }
    XCTAssertEqual(status("2026-12-14"), .active)
    XCTAssertEqual(status("2026-12-15"), .settled)
    let today = "2026-12-13"
    try loan.recordDatedPayment(Payment(installment: 1, date: today, principal: 1_000_000, interest: 0), today: today)
    XCTAssertEqual(status(today), .active)
    XCTAssertEqual(status("2026-12-15"), .overdue)
    let payoff = try loan.datedPayoff(on: today, today: today)
    try loan.recordDatedPayment(payoff, today: today)
    XCTAssertEqual(status(today), .settled)
    XCTAssertEqual(status("2026-12-12"), .active)
    loan.archivedOn = today
    XCTAssertEqual(status(today), .archived)
    loan.archivedOn = nil
    XCTAssertEqual(status(today), .settled)
  }
}
