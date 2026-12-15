import XCTest
@testable import LedgerCore

final class LoanRecordOrderTests: XCTestCase {
  private func loan(_ name: String = "张先生", owner: UUID, start: String) -> Loan {
    Loan(owner: owner, person: name, direction: .lent, principal: 100_000,
      annualRate: 0, months: 1, method: .lumpSum, start: start, firstDue: "2027-01-01")
  }
  func testReorderPersistsAndPreservesCompletedRecordsAndHistory() throws {
    let owner = UUID()
    var a = loan(owner: owner, start: "2025-01-01")
    a.payments = [Payment(installment: 1, date: "2026-01-01", principal: 100_000, interest: 0)]
    let b = loan(owner: owner, start: "2025-02-01"), c = loan(owner: owner, start: "2025-03-01")
    var ledger = Ledger(); ledger.loans = [c, b, a]
    try ledger.moveLoan(c.id, relativeTo: a.id, after: false)
    XCTAssertEqual(LoanRecordOrder.sorted(ledger.loans).map(\.id), [c.id, a.id, b.id])
    XCTAssertEqual(ledger.loans.first { $0.id == a.id }?.payments, a.payments)
    let restored = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger))
    XCTAssertEqual(LoanRecordOrder.sorted(restored.loans).map(\.id), [c.id, a.id, b.id])
    try ledger.moveLoan(c.id, relativeTo: b.id, after: true)
    XCTAssertEqual(LoanRecordOrder.sorted(ledger.loans).map(\.id), [a.id, b.id, c.id])
    var draft = a; draft.principal = 120_000
    let saved = ledger.loans.first { $0.id == a.id }!
    XCTAssertEqual(try saved.revisingTerms(with: draft).displayOrder, saved.displayOrder)
  }
  func testRejectsOtherPersonBookAndDirectionWithoutMutation() throws {
    let owner = UUID(), a = loan(owner: owner, start: "2025-01-01")
    var otherDirection = a; otherDirection.id = UUID(); otherDirection.direction = .borrowed
    let others = [loan("李女士", owner: owner, start: "2025-01-01"),
      loan(owner: UUID(), start: "2025-01-01"), otherDirection]
    for other in others {
      var ledger = Ledger(); ledger.loans = [a, other]
      XCTAssertThrowsError(try ledger.moveLoan(a.id, relativeTo: other.id, after: false))
      XCTAssertEqual(ledger.loans, [a, other])
    }
  }
  func testLegacyOrderDecodesAndNewRecordsFollowManualOrder() throws {
    let a = loan(owner: UUID(), start: "2025-01-01")
    var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(a)) as! [String: Any]
    object.removeValue(forKey: "displayOrder")
    let old = try JSONDecoder().decode(Loan.self, from: JSONSerialization.data(withJSONObject: object))
    XCTAssertNil(old.displayOrder)
    var ranked = loan(owner: a.owner, start: "2025-02-01"); ranked.displayOrder = 0
    XCTAssertEqual(LoanRecordOrder.sorted([old, ranked]).map(\.id), [ranked.id, old.id])
  }
  func testPrincipalOnlyPartialAndFullRepayment() throws {
    var item = loan(owner: UUID(), start: "2025-01-01"); item.onDemand = true
    try item.recordPrincipalRepayment(40_000, on: "2026-10-01", today: "2026-10-05")
    XCTAssertEqual(LoanSnapshot(loan: item, on: "2026-10-05").balance.principal, 60_000)
    try item.recordPrincipalRepayment(60_000, on: "2026-10-05", today: "2026-10-05")
    XCTAssertTrue(LoanSnapshot(loan: item, on: "2026-10-05").closed)
    XCTAssertEqual(item.payments.map(\.interest), [0, 0])
    XCTAssertThrowsError(try item.recordPrincipalRepayment(1, on: "2026-10-05", today: "2026-10-05"))
  }
  func testPrincipalRepaymentRejectsScheduledLoansAndInvalidDates() {
    var item = loan(owner: UUID(), start: "2025-01-01")
    XCTAssertThrowsError(try item.recordPrincipalRepayment(1, on: "2026-10-05", today: "2026-10-05"))
    item.onDemand = true
    for date in ["2024-12-31", "2026-10-06", "invalid"] {
      XCTAssertThrowsError(try item.recordPrincipalRepayment(1, on: date, today: "2026-10-05"))
    }
    XCTAssertTrue(item.payments.isEmpty)
  }
}
