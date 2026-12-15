import XCTest
@testable import LedgerCore

final class BorrowingNameTests: XCTestCase {
  private func loan() -> Loan {
    Loan(owner: UUID(), person: "测试联系人", direction: .borrowed, principal: 120_000,
      annualRate: 12, months: 3, method: .principal, start: "2026-09-01", firstDue: "2026-10-01")
  }
  func testOptionalNameSurvivesCodingAndOldLedgerWithoutNameStillLoads() throws {
    var item = loan(); item.borrowingName = "闪电贷"
    let data = try JSONEncoder().encode(item)
    XCTAssertEqual(try JSONDecoder().decode(Loan.self, from: data).borrowingName, "闪电贷")
    var old = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    old.removeValue(forKey: "borrowingName")
    let loaded = try JSONDecoder().decode(Loan.self, from: JSONSerialization.data(withJSONObject: old))
    XCTAssertNil(loaded.borrowingName)
    XCTAssertEqual(loaded.person, "测试联系人")
  }
  func testChangingNameKeepsHistoryAndDistinguishesMonthlyContracts() throws {
    var original = loan()
    original.payments = [Payment(installment: 1, date: "2026-10-01", principal: 40_000, interest: 1_200)]
    var draft = original; draft.borrowingName = "闪电贷"
    let revised = try original.revisingTerms(with: draft)
    XCTAssertEqual(revised.payments, original.payments)
    XCTAssertEqual(revised.id, original.id)
    XCTAssertEqual(revised.borrowingName, "闪电贷")
    let history = LoanMonthlyHistory(snapshots: [LoanSnapshot(loan: revised, on: "2026-10-21")],
      person: revised.person, direction: .borrowed, on: "2026-10-21")
    XCTAssertTrue(history.periods(all: true)[0].items[0].contract.contains("闪电贷"))
    XCTAssertEqual(history.periods(all: true)[0].total, 41_200)
  }
}
