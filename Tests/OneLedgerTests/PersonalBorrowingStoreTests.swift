import XCTest
import LedgerCore
@testable import OneLedger

final class PersonalBorrowingStoreTests: XCTestCase {
  @MainActor func testAdditionalBorrowingKeepsIndependentTermsAndPersistsHistory() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let owner = try XCTUnwrap(store.owner)
    var first = Loan(owner: owner, person: "测试出借人", direction: .borrowed, principal: 1_000_000,
      annualRate: 0, months: 1, method: .lumpSum, start: "2026-01-01", firstDue: "2026-12-01")
    first.personalBorrowing = true
    first.agreedInterest = 50_000
    first.payments = [Payment(installment: 1, date: "2026-02-01", principal: 200_000, interest: 10_000)]
    try store.saveLoan(first, attachments: [])
    var additional = Loan(owner: owner, person: first.person, direction: .borrowed, principal: 500_000,
      annualRate: 6, months: 1, method: .lumpSum, start: "2026-03-01", firstDue: "2027-03-01")
    additional.personalBorrowing = true
    try store.saveLoan(additional, attachments: [])
    let reopened = LedgerStore(directory: folder)
    XCTAssertEqual(reopened.loans.count, 2)
    XCTAssertTrue(reopened.loans.allSatisfy(\.isPersonalBorrowing))
    let totals = LoanPersonTotals(snapshots: reopened.loans.map { LoanSnapshot(loan: $0, on: "2026-10-04") })
    XCTAssertEqual(totals.remainingPrincipal, 1_300_000)
    XCTAssertEqual(totals.paidTotal, 210_000)
    XCTAssertEqual(totals.paidInterest, 10_000)
    XCTAssertEqual(reopened.loans.first { $0.id == first.id }?.agreedInterest, 50_000)
    XCTAssertTrue(reopened.loans.allSatisfy { $0.note.isEmpty })
    XCTAssertTrue(reopened.ledger.valuations.isEmpty, "Borrowing must not silently update cash accounts")
  }
}
