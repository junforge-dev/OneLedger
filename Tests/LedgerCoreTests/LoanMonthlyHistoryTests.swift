import XCTest
@testable import LedgerCore

final class LoanMonthlyHistoryTests: XCTestCase {
  private let owner = UUID()
  private func loan(start: String = "2026-08-01", first: String = "2026-09-01", months: Int = 3) -> Loan {
    Loan(owner: owner, person: "测试甲", direction: .lent, principal: 120_000,
      annualRate: 12, months: months, method: .principal, start: start, firstDue: first)
  }
  private func history(_ loans: [Loan], direction: LoanDirection = .lent) -> LoanMonthlyHistory {
    LoanMonthlyHistory(snapshots: loans.map { LoanSnapshot(loan: $0, on: "2026-10-16") },
      person: "测试甲", direction: direction, on: "2026-10-16")
  }
  func testCombinesEntireHistoricalAndFutureMonthsWithoutLosingSettledLoans() {
    let first = loan()
    let second = loan(first: "2026-09-15")
    let closed = loan(start: "2026-07-01", first: "2026-08-01", months: 1)
    var archive = first; archive.id = UUID(); archive.archivedOn = "2026-10-01"
    var other = first; other.id = UUID(); other.person = "测试乙"
    var borrowed = first; borrowed.id = UUID(); borrowed.direction = .borrowed
    let result = history([first, second, closed, archive, other, borrowed])
    let periods = result.periods(all: false)
    XCTAssertEqual(periods.first?.month, "2026-04")
    XCTAssertEqual(periods.last?.month, "2027-10")
    XCTAssertEqual(periods.count, 19)
    XCTAssertEqual(periods.first { $0.month == "2026-08" }?.total, 121_200)
    let october = periods.first { $0.month == "2026-10" }!
    XCTAssertEqual(october.principal, 80_000)
    XCTAssertEqual(october.interest, 1_600)
    XCTAssertEqual(october.items.count, 2)
    XCTAssertEqual(periods.first { $0.month == "2026-11" }?.total, 80_800)
    XCTAssertEqual(result.periods(all: true).first?.month, "2026-08")
    XCTAssertEqual(result.periods(all: true).last?.month, "2026-11")
  }
  func testStagedAmountsAndFutureBorrowingRemainVisibleAcrossYears() {
    var staged = loan(start: "2026-10-01", first: "2026-11-01", months: 5)
    staged.annualRate = 24
    staged.introductoryInterest = IntroductoryInterest(months: 2, annualRate: 12)
    let result = history([staged]).periods(all: true)
    XCTAssertEqual(result.map(\.total), [1_200, 1_200, 42_400, 41_600, 40_800])
    XCTAssertEqual(result.map(\.month), ["2026-11", "2026-12", "2027-01", "2027-02", "2027-03"])
    var borrowed = loan(start: "2026-12-01", first: "2027-01-01", months: 1)
    borrowed.direction = .borrowed
    let plan = history([borrowed], direction: .borrowed).periods(all: true)
    XCTAssertEqual(plan.first?.month, "2027-01")
    XCTAssertEqual(plan.first?.total, 121_200)
  }
  func testCallableUsesStartingMonthProjectsTwelveMonthsAndIncludesActualPrincipalOnce() {
    var item = loan(start: "2026-09-04", first: "2026-10-04", months: 1)
    item.method = .interestOnly; item.onDemand = true; item.annualRate = 0
    item.fixedMonthlyInterest = 3_000
    item.payments = [Payment(installment: 0, date: "2026-10-05", principal: 20_000, interest: 0),
                     Payment(installment: 0, date: "2026-10-10", principal: 10_000, interest: 0)]
    let history = history([item])
    let periods = history.periods(all: true)
    XCTAssertEqual(periods.first?.month, "2026-09")
    XCTAssertEqual(periods.last?.month, "2027-10")
    XCTAssertEqual(periods.first?.total, 3_000)
    let october = periods.first { $0.month == "2026-10" }!
    XCTAssertEqual(october.total, 33_000)
    XCTAssertEqual(Set(october.items.map(\.id)).count, 3)
    XCTAssertEqual(periods.last?.total, 3_000)
    XCTAssertEqual(periods.reduce(0) { $0 + $1.principal }, 30_000)
    XCTAssertTrue(history.hasInterestProjection)
  }
  func testCallableFinalReturnAndUnscheduledPrincipalDoNotBecomeFutureObligations() {
    var monthly = loan(start: "2026-09-01", first: "2026-10-01", months: 1)
    monthly.method = .interestOnly; monthly.onDemand = true; monthly.annualRate = 0
    monthly.fixedMonthlyInterest = 3_000
    monthly.payments = [Payment(installment: 0, date: "2026-10-01", principal: 120_000, interest: 0)]
    var undated = loan(); undated.method = .lumpSum; undated.onDemand = true
    let result = history([monthly, undated])
    let periods = result.periods(all: true)
    XCTAssertEqual(periods.map(\.month), ["2026-09", "2026-10"])
    XCTAssertEqual(periods.map(\.total), [3_000, 120_000])
    XCTAssertFalse(result.hasInterestProjection)
  }
}
