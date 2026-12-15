import XCTest
@testable import LedgerCore

final class LoanArchiveTests: XCTestCase {
  private func archive(_ loan: Loan) throws -> Loan {
    var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(loan)) as? [String: Any])
    json["archivedOn"] = "2026-10-12"
    return try JSONDecoder().decode(Loan.self, from: JSONSerialization.data(withJSONObject: json))
  }
  func testArchivedLoansExcludedFromAllFinancialAggregatesButHistoryPreserved() throws {
    var ledger = Ledger()
    let owner = ledger.people[0].id
    let active = Loan(owner: owner, person: "测试", direction: .lent, principal: 120_000,
      annualRate: 12, months: 12, method: .principal, start: "2026-09-01", firstDue: "2026-10-01")
    let archived = try archive(active)
    var borrowed = archived; borrowed.id = UUID(); borrowed.direction = .borrowed
    var replacement = active; replacement.id = UUID()
    ledger.loans = [archived, borrowed, replacement]
    try ledger.validate()
    let snapshots = ledger.loans.map { LoanSnapshot(loan: $0, on: "2026-11-12") }
    let expected = LoanSnapshot(loan: replacement, on: "2026-11-12")
    XCTAssertEqual(ledger.totals(on: "2026-11-12").lent, expected.balance.principal)
    XCTAssertEqual(ledger.totals(on: "2026-11-12").debt, 0)
    XCTAssertEqual(CounterpartyBalance.grouping(snapshots).first?.lentPrincipal, expected.balance.principal)
    XCTAssertEqual(CounterpartyBalance.grouping(snapshots).first?.borrowedPrincipal, 0)
    XCTAssertEqual(LoanMonthlyCollection(snapshots: snapshots, month: "2026-11").total,
      LoanMonthlyCollection(snapshots: [expected], month: "2026-11").total)
    XCTAssertTrue(LoanMonthlyCollection.scheduledItems(snapshots: snapshots).allSatisfy { $0.loan == replacement.id })
    XCTAssertTrue(LoanForecast(snapshots: snapshots, direction: .lent, on: "2026-11-12").future.allSatisfy { $0.loan == replacement.id })
    XCTAssertTrue(LoanForecast(snapshots: snapshots, direction: .borrowed, on: "2026-11-12").future.isEmpty)
    XCTAssertEqual(archived.remaining(on: "2026-11-12"), 0)
    XCTAssertEqual(archived.balanceDue(on: "2026-11-12").principal, 0)
    let history = LoanSnapshot(loan: archived, on: "2027-12-01")
    let atArchive = LoanSnapshot(loan: active, on: "2026-10-12")
    XCTAssertEqual(history.schedule, atArchive.schedule)
    XCTAssertEqual(history.paidTotal, atArchive.paidTotal)
    XCTAssertEqual(history.balance.principal, atArchive.balance.principal)
    XCTAssertEqual(history.balance.interest, atArchive.balance.interest)
    XCTAssertEqual(archived.payments, active.payments)
  }
  func testArchiveRoundTripRestoreAndLegacyCompatibility() throws {
    let loan = Loan(owner: UUID(), person: "测试", direction: .lent, principal: 120_000,
      annualRate: 12, months: 12, method: .interestOnly, start: "2026-09-01", firstDue: "2026-10-01")
    XCTAssertFalse(try JSONDecoder().decode(Loan.self, from: JSONEncoder().encode(loan)).isArchived)
    let archived = try archive(loan)
    var restored = try JSONDecoder().decode(Loan.self, from: JSONEncoder().encode(archived))
    XCTAssertEqual(restored.archivedOn, "2026-10-12")
    XCTAssertEqual(try archived.revisingTerms(with: loan).archivedOn, archived.archivedOn)
    restored.archivedOn = nil
    XCTAssertEqual(restored, loan)
    XCTAssertEqual(restored.remaining(on: "2026-11-12"), loan.principal)
    var invalid = archived; invalid.archivedOn = "not a date"
    XCTAssertThrowsError(try invalid.validate())
  }
  func testCallableHistoryStopsAtArchiveWithoutCreatingRepayments() throws {
    var original = Loan(owner: UUID(), person: "测试", direction: .lent, principal: 120_000,
      annualRate: 0, months: 12, method: .interestOnly, start: "2026-09-01", firstDue: "2026-10-01")
    original.onDemand = true; original.fixedMonthlyInterest = 1_000
    var archived = try archive(original)
    let atArchive = LoanSnapshot(loan: original, on: "2026-10-12")
    let later = LoanSnapshot(loan: archived, on: "2027-12-01")
    XCTAssertEqual(later.balance.interest, atArchive.balance.interest)
    XCTAssertEqual(later.paidTotal, atArchive.paidTotal)
    XCTAssertEqual(later.schedule, atArchive.schedule)
    XCTAssertTrue(archived.payments.isEmpty)
    XCTAssertThrowsError(try archived.recordPrincipalRepayment(1_000, on: "2026-10-12"))
    XCTAssertTrue(LoanForecast(snapshots: [later], direction: .lent, on: "2027-12-01").unscheduled.isEmpty)
  }

}
