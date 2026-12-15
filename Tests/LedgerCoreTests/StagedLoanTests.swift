import XCTest
@testable import LedgerCore

final class StagedLoanTests: XCTestCase {
  // Decode the proposed optional field to verify existing backups remain compatible.
  private func staged(months: Int = 2, rate: Double = 12, repaymentRate: Decimal = 24,
                      method: RepaymentMethod = .principal, total: Int = 5) throws -> Loan {
    let base = Loan(owner: UUID(), person: "阶段测试", direction: .lent, principal: 120_000,
      annualRate: repaymentRate, months: total, method: method, start: "2026-01-31", firstDue: "2026-02-28")
    var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
    json["introductoryInterest"] = ["months": months, "annualRate": rate]
    return try JSONDecoder().decode(Loan.self, from: JSONSerialization.data(withJSONObject: json))
  }

  func testInterestOnlyThenPrincipalAtIndependentRate() throws {
    let loan = try staged(); try loan.validate()
    let rows = loan.schedule(on: "2026-02-01")
    XCTAssertEqual(rows.map(\.principal), [0, 0, 40_000, 40_000, 40_000])
    XCTAssertEqual(rows.map(\.interest), [1_200, 1_200, 2_400, 1_600, 800])
    XCTAssertEqual(rows.map(\.date), ["2026-02-28", "2026-03-28", "2026-04-28", "2026-05-28", "2026-06-28"])
    XCTAssertEqual(rows.map(\.number), [1, 2, 3, 4, 5])
  }

  func testAnnuityUsesOnlySecondStageDurationAndClosesRounding() throws {
    let loan = try staged(rate: 24, repaymentRate: 12, method: .annuity)
    let rows = loan.schedule
    XCTAssertEqual(rows.prefix(2).map(\.interest), [2_400, 2_400])
    XCTAssertEqual(rows.suffix(3).map(\.total), [40_803, 40_803, 40_802])
    XCTAssertEqual(rows.reduce(0) { $0 + $1.principal }, 120_000)
    XCTAssertEqual(rows.last?.principal, 40_398)
  }

  func testMonthlyTotalsAccrualAndAutomaticSettlementsAcrossTransition() throws {
    let loan = try staged()
    let snapshot = LoanSnapshot(loan: loan, on: "2026-04-12")
    XCTAssertEqual(snapshot.balance.principal, 120_000)
    XCTAssertEqual(snapshot.paidInterest, 2_400)
    // 15 of 31 days in the first amortizing period, at the second-stage rate.
    XCTAssertEqual(snapshot.balance.interest, 1_161)
    XCTAssertEqual(LoanMonthlyCollection(snapshots: [snapshot], month: "2026-03").total, 1_200)
    XCTAssertEqual(LoanMonthlyCollection(snapshots: [snapshot], month: "2026-04").total, 42_400)
    XCTAssertEqual(LoanSnapshot(loan: loan, on: "2026-04-29").balance.principal, 80_000)
    let closed = LoanSnapshot(loan: loan, on: "2026-06-29")
    XCTAssertTrue(closed.closed)
    XCTAssertEqual(closed.paidInterest, 7_200)
  }

  func testZeroRatesAndOneFinalInstallment() throws {
    let loan = try staged(months: 1, rate: 0, repaymentRate: 0, method: .annuity, total: 2)
    try loan.validate()
    XCTAssertEqual(loan.schedule.map(\.principal), [0, 120_000])
    XCTAssertEqual(loan.schedule.map(\.interest), [0, 0])
  }

  func testInvalidStagesRejected() throws {
    for item in [try staged(months: 0), try staged(months: 5), try staged(rate: -1),
                 try staged(rate: 101), try staged(rate: 1.1234567), try staged(method: .interestOnly)] {
      XCTAssertThrowsError(try item.validate())
    }
    var loan = try staged(); loan.onDemand = true
    XCTAssertThrowsError(try loan.validate())
    loan = try staged(); loan.direction = .borrowed
    XCTAssertThrowsError(try loan.validate())
  }

  func testBackupRoundTripRetainsStageAndLegacyLoanUnaffected() throws {
    let loan = try staged()
    let roundTrip = try JSONDecoder().decode(Loan.self, from: JSONEncoder().encode(loan))
    XCTAssertEqual(roundTrip.schedule.first?.principal, 0)
    XCTAssertEqual(roundTrip.schedule[2].interest, 2_400)
    let legacy = Loan(owner: UUID(), person: "旧借款", direction: .lent, principal: 120_000,
      annualRate: 12, months: 3, method: .principal, start: "2026-01-01", firstDue: "2026-02-01")
    XCTAssertEqual(try JSONDecoder().decode(Loan.self, from: JSONEncoder().encode(legacy)).schedule.first?.principal, 40_000)
  }
}
