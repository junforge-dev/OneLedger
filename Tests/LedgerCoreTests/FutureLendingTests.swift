import XCTest
@testable import LedgerCore

final class FutureLendingTests: XCTestCase {
  func testRecordedLendingCountsBeforeInterestStartsAndKeepsFuturePlan() throws {
    var ledger = Ledger()
    var loan = Loan(owner: ledger.people[0].id, person: "测试借款人", direction: .lent,
      principal: 23_697_400, annualRate: 18.5, months: 66, method: .annuity,
      start: "2026-11-01", firstDue: "2026-12-01")
    loan.introductoryInterest = IntroductoryInterest(months: 6, annualRate: 18.5)
    ledger.loans = [loan]
    let date = "2026-10-12"
    let snapshot = LoanSnapshot(loan: loan, on: date)
    XCTAssertEqual(snapshot.balance.principal, loan.principal)
    XCTAssertEqual(snapshot.balance.interest, 0)
    XCTAssertEqual(snapshot.paidTotal, 0)
    XCTAssertEqual(loan.remaining(on: date), loan.principal)
    XCTAssertEqual(ledger.totals(on: date).lent, loan.principal)
    XCTAssertEqual(ledger.counterpartyBalances(owner: loan.owner, on: date).first?.lentPrincipal, loan.principal)
    XCTAssertEqual(ledger.counterparties(owner: loan.owner, direction: .lent, on: date).first?.remaining, loan.principal)
    XCTAssertEqual(LoanMonthlyCollection(snapshots: [snapshot], month: "2026-10").total, 0)
    XCTAssertEqual(LoanMonthlyCollection(snapshots: [snapshot], month: "2026-12").interest, loan.schedule[0].interest)
    XCTAssertEqual(ledger.loanForecast(owner: loan.owner, direction: .lent, on: date).future.first?.date, "2026-12-01")
    loan.archivedOn = date; ledger.loans = [loan]
    XCTAssertEqual(ledger.totals(on: date).lent, 0)
    XCTAssertTrue(ledger.counterpartyBalances(owner: loan.owner, on: date).isEmpty)
  }

  func testFirstDueMustFollowStartAcrossDatedMethods() throws {
    for method in RepaymentMethod.allCases {
      var loan = Loan(owner: UUID(), person: "测试", direction: .lent, principal: 120_000,
        annualRate: 12, months: 12, method: method, start: "2026-12-01", firstDue: "2026-12-01")
      XCTAssertThrowsError(try loan.validate())
      loan.firstDue = "2026-11-30"
      XCTAssertThrowsError(try loan.validate())
      loan.firstDue = "2027-01-01"
      XCTAssertNoThrow(try loan.validate())
      loan.firstDue = "2026-12-15"
      XCTAssertNoThrow(try loan.validate(), "允许手动指定晚于起息日的首期日期")
      if method == .interestOnly {
        loan.onDemand = true; loan.firstDue = loan.start
        XCTAssertThrowsError(try loan.validate())
      }
    }
    var staged = Loan(owner: UUID(), person: "测试", direction: .lent, principal: 120_000,
      annualRate: 24, months: 5, method: .principal, start: "2026-12-01", firstDue: "2026-12-01")
    staged.introductoryInterest = IntroductoryInterest(months: 2, annualRate: 12)
    XCTAssertThrowsError(try staged.validate())
  }
}
