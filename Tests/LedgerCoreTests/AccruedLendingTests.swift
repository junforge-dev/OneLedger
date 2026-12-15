import XCTest
@testable import LedgerCore

final class AccruedLendingTests: XCTestCase {
  private func loan(method: RepaymentMethod = .interestOnly) -> Loan {
    Loan(owner: UUID(), person: "测试借款人", direction: .lent, principal: 120_000,
      annualRate: 12, months: 3, method: method, start: "2026-01-01", firstDue: "2026-02-01")
  }

  func testOnlyEarnedInterestIsAddedAndMonthlyPlanIsUnchanged() {
    let item = loan()
    XCTAssertEqual(item.balanceDue(on: "2025-12-31").interest, 0)
    XCTAssertEqual(item.balanceDue(on: "2026-01-01").interest, 0)
    XCTAssertEqual(item.balanceDue(on: "2026-01-16").interest, 581)
    XCTAssertEqual(item.balanceDue(on: "2026-02-01").interest, 1200)
    XCTAssertEqual(item.balanceDue(on: "2026-02-15").interest, 600)
    XCTAssertEqual(item.schedule(on: "2026-02-15")[1].interest, 1200)
    XCTAssertEqual(item.balanceDue(on: "2026-04-02").interest, 0)
    let amortizing = loan(method: .principal)
    XCTAssertEqual(amortizing.balanceDue(on: "2026-02-15").principal, 80_000)
    XCTAssertEqual(amortizing.balanceDue(on: "2026-02-15").interest, 400)
  }

  func testDeferredPartialAndPrepaidInterestAreNotDuplicated() {
    var item = loan()
    item.receipts = [LentReceipt(installment: 1, received: false, deferredDate: "2026-06-01")]
    XCTAssertEqual(item.balanceDue(on: "2026-02-15").interest, 1800)
    item.payments = [Payment(installment: 1, date: "2026-02-01", principal: 0, interest: 400)]
    XCTAssertEqual(item.balanceDue(on: "2026-02-15").interest, 1400)
    item.payments.append(Payment(installment: 2, date: "2026-02-10", principal: 0, interest: 1200))
    XCTAssertEqual(item.balanceDue(on: "2026-02-15").interest, 800)
    item.payments[1].date = "2026-02-20"
    XCTAssertEqual(item.balanceDue(on: "2026-02-15").interest, 1400)
  }

  func testLumpSumAccrualUsesPrincipalChangesAndStopsAtMaturity() throws {
    var item = loan(method: .lumpSum)
    item.principal = 3_650_000; item.annualRate = 10
    item.firstDue = "2027-01-01"
    item.payments = [Payment(installment: 1, date: "2026-01-11", principal: 1_825_000, interest: 2000)]
    try item.validate()
    XCTAssertEqual(item.balanceDue(on: "2026-01-21").interest, 13_000)
    XCTAssertEqual(item.balanceDue(on: "2026-01-21").principal, 1_825_000)
    XCTAssertEqual(item.balanceDue(on: "2027-02-01").interest, item.balanceDue(on: "2027-01-01").interest)
  }

  func testFixedMonthlyAmountSurvivesPartialPrincipalReturnsAndProratesClosure() throws {
    var item = loan()
    item.principal = 1_000_000; item.annualRate = 0; item.onDemand = true
    item.fixedMonthlyInterest = 30_000
    item.payments = [Payment(installment: 0, date: "2026-02-08", principal: 200_000, interest: 0),
      Payment(installment: 2, date: "2026-02-10", principal: 0, interest: 3000)]
    try item.validate()
    XCTAssertEqual(item.schedule(on: "2026-02-15").first { $0.number == 2 }?.interest, 30_000)
    XCTAssertEqual(item.balanceDue(on: "2026-02-15").interest, 12_000)
    XCTAssertEqual(item.balanceDue(on: "2026-02-15").principal, 800_000)
    item.payments.append(Payment(installment: 0, date: "2026-02-15", principal: 800_000, interest: 0))
    try item.validate()
    let schedule = item.schedule(on: "2026-02-20")
    XCTAssertEqual(schedule.first { $0.number == 2 }?.interest, 15_000)
    XCTAssertFalse(schedule.contains { $0.number == 3 })
    XCTAssertEqual(item.balanceDue(on: "2026-02-20").interest, 12_000)
    XCTAssertEqual(item.balanceDue(on: "2026-02-20").principal, 0)
    XCTAssertEqual(try JSONDecoder().decode(Loan.self, from: JSONEncoder().encode(item)), item)
  }

  func testFixedMonthlyValidationAndLeapMonth() throws {
    var item = loan()
    XCTAssertNil(try JSONDecoder().decode(Loan.self, from: JSONEncoder().encode(item)).fixedMonthlyInterest)
    item.onDemand = true; item.annualRate = 0; item.fixedMonthlyInterest = 2900
    item.start = "2024-01-31"; item.firstDue = "2024-02-29"
    try item.validate()
    XCTAssertEqual(item.balanceDue(on: "2024-02-15").interest, 1500)
    item.onDemand = false
    XCTAssertThrowsError(try item.validate())
    item.onDemand = true; item.annualRate = 6
    XCTAssertThrowsError(try item.validate())
    item.annualRate = 0; item.fixedMonthlyInterest = 0
    XCTAssertThrowsError(try item.validate())
    item.fixedMonthlyInterest = 2900; item.direction = .borrowed
    XCTAssertThrowsError(try item.validate())
  }
  func testSharedSnapshotsIncludeLentPrincipalBeforeInterestStarts() throws {
    let lent = loan()
    var borrowed = loan(); borrowed.direction = .borrowed; borrowed.principal = 60_000
    var personal = borrowed; personal.id = UUID(); personal.person = "  测试借款人  "
    personal.personalBorrowing = true
    var future = loan(); future.person = "未来借款人"; future.start = "2027-01-01"; future.firstDue = "2027-02-01"
    let grouped = CounterpartyBalance.grouping([lent, borrowed, personal, future].map { LoanSnapshot(loan: $0, on: "2026-01-16") })
    XCTAssertEqual(grouped.count, 2)
    let futureBalance = try XCTUnwrap(grouped.first { $0.person == "未来借款人" })
    XCTAssertEqual(futureBalance.lentPrincipal, future.principal)
    XCTAssertEqual(futureBalance.lentInterest, 0)
    let balance = try XCTUnwrap(grouped.first { $0.person != "未来借款人" })
    XCTAssertEqual(balance.lentPrincipal, 120_000)
    XCTAssertEqual(balance.lentInterest, 581)
    XCTAssertEqual(balance.borrowedPrincipal, 120_000)
  }

}
