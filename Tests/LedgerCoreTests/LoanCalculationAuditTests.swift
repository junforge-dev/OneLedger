import XCTest
@testable import LedgerCore

final class LoanCalculationAuditTests: XCTestCase {
  private func staged(_ method: RepaymentMethod = .annuity) -> Loan {
    var loan = Loan(owner: UUID(), person: "核算对象", direction: .lent, principal: 120_000,
      annualRate: 24, months: 5, method: method, start: "2026-11-01", firstDue: "2026-12-01")
    loan.introductoryInterest = IntroductoryInterest(months: 2, annualRate: 12)
    return loan
  }
  func testIndependentAnnuityReferenceAndStageBoundary() throws {
    let loan = staged()
    try loan.validate()
    let rows = loan.schedule
    // Independently calculated: 1200 at 24% / 12 over 3 payments; opening phase at 12%.
    XCTAssertEqual(rows.map(\.interest), [1200, 1200, 2400, 1616, 816])
    XCTAssertEqual(rows.map(\.principal), [0, 0, 39211, 39995, 40794])
    XCTAssertEqual(rows.map(\.total), [1200, 1200, 41611, 41611, 41610])
    XCTAssertEqual(loan.firstAmortizingDate, "2027-02-01")
    let before = LoanSnapshot(loan: loan, on: "2027-01-31")
    XCTAssertEqual(before.balance.principal, 120_000)
    XCTAssertEqual(before.paidInterest, 2400)
    XCTAssertEqual(before.balance.interest, 2323) // 30 / 31 of February's interest
    let after = LoanSnapshot(loan: loan, on: "2027-02-02")
    XCTAssertEqual(after.balance.principal, 80789)
    XCTAssertEqual(after.paidInterest, 4800)
    XCTAssertEqual(after.balance.interest, 58) // 1 / 28 of March's interest
  }
  func testLargerAnnuityAndLastCentAdjustment() {
    var loan = staged()
    loan.principal = 23_697_400; loan.months = 66; loan.annualRate = Decimal(string: "18.5")!
    loan.introductoryInterest = IntroductoryInterest(months: 6, annualRate: loan.annualRate)
    let rows = loan.schedule
    XCTAssertEqual(rows.prefix(6).map(\.interest), Array(repeating: 365335, count: 6))
    XCTAssertEqual(rows[6].principal, 242887)
    XCTAssertEqual(rows[6].total, 608222)
    XCTAssertEqual(rows.last?.total, 608260)
    XCTAssertEqual(rows.reduce(0) { $0 + $1.principal }, loan.principal)
    XCTAssertEqual(rows.reduce(0) { $0 + $1.interest }, 14_987_968)
  }
  func testPrincipalConservationAcrossRatesTermsAndMonthEnds() throws {
    for method in [RepaymentMethod.annuity, .principal] {
      for p: Int64 in [1, 101, 100001, 23_697_400, 100_000_000_000_000] {
        for rate in [Decimal(0), Decimal(string: "0.000001")!, Decimal(string: "18.5")!, Decimal(100)] {
          for (initial, tail) in [(1, 1), (6, 60), (12, 348)] {
            var loan = staged(method); loan.principal = p; loan.annualRate = rate
            loan.months = initial + tail; loan.introductoryInterest = IntroductoryInterest(months: initial, annualRate: 6)
            loan.start = "2024-01-31"; loan.firstDue = "2024-02-29"
            try loan.validate()
            let rows = loan.schedule
            XCTAssertEqual(rows.count, initial + tail)
            XCTAssertTrue(rows.allSatisfy { $0.principal >= 0 && $0.interest >= 0 })
            XCTAssertEqual(rows.reduce(0) { $0 + $1.principal }, p)
            XCTAssertTrue(rows.prefix(initial).allSatisfy { $0.principal == 0 })
            XCTAssertEqual(rows[initial].date, Day.addMonths(loan.firstDue, initial))
            let closed = LoanSnapshot(loan: loan, on: Day.addMonths(loan.firstDue, loan.months))
            XCTAssertEqual(closed.balance.principal, 0)
            XCTAssertEqual(closed.paidPrincipal, p)
          }
        }
      }
    }
  }
  func testMonthlyPlanCombinesAllContractsWithoutCountingArchivedOrCallablePrincipal() {
    let phase = staged(.principal)
    var second = phase; second.id = UUID(); second.introductoryInterest = nil
    second.annualRate = 0; second.months = 3; second.principal = 30_000
    var monthly = phase; monthly.id = UUID(); monthly.introductoryInterest = nil
    monthly.method = .interestOnly; monthly.onDemand = true; monthly.annualRate = 0
    monthly.fixedMonthlyInterest = 2000
    var archived = phase; archived.id = UUID(); archived.archivedOn = "2026-11-01"
    for day in ["2026-10-12", "2026-12-01", "2026-12-31", "2027-04-15"] {
      let snapshots = [phase, second, monthly, archived].map { LoanSnapshot(loan: $0, on: day) }
      let dec = LoanMonthlyCollection(snapshots: snapshots, month: "2026-12")
      XCTAssertEqual(dec.principal, 10000)
      XCTAssertEqual(dec.interest, 3200)
      XCTAssertEqual(dec.total, 13200)
      let feb = LoanMonthlyCollection(snapshots: snapshots, month: "2027-02")
      XCTAssertEqual(feb.principal, 50000)
      XCTAssertEqual(feb.interest, 4400)
      XCTAssertEqual(feb.total, 54400)
      let items = LoanMonthlyCollection.scheduledItems(snapshots: snapshots).filter { $0.collectionMonth == "2026-12" }
      XCTAssertEqual(LoanDueGroup.grouping(items).first?.total, dec.total)
    }
  }
}
