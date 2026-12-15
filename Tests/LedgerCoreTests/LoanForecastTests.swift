import XCTest
@testable import LedgerCore

final class LoanForecastTests: XCTestCase {
  func testMonthlyForecastSeparatesBooksDirectionsPartialPaymentsAndOverdue() {
    var ledger = Ledger()
    let owner = ledger.people[0].id
    var loan = Loan(owner: owner, person: "张先生", direction: .lent, principal: 120000,
      annualRate: 12, months: 3, method: .principal, start: "2026-08-10", firstDue: "2026-09-10")
    loan.payments = [Payment(installment: 1, date: "2026-09-10", principal: 10000, interest: 200),
                     Payment(installment: 2, date: "2026-09-14", principal: 5000, interest: 100)]
    var otherBook = loan; otherBook.id = UUID(); otherBook.owner = UUID()
    var borrowed = loan; borrowed.id = UUID(); borrowed.direction = .borrowed
    ledger.loans = [loan, otherBook, borrowed]
    let result = ledger.loanForecast(owner: owner, direction: .lent, on: "2026-09-15")
    XCTAssertEqual(result.current.total, 31000, "This month includes its explicitly unpaid earlier installments")
    XCTAssertEqual(result.overdue.principal, 30000)
    XCTAssertEqual(result.overdue.interest, 1000)
    XCTAssertEqual(result.next.principal, 35000)
    XCTAssertEqual(result.next.interest, 700)
    XCTAssertEqual(result.next.items.map(\.loan), [loan.id])
    XCTAssertEqual(ledger.loanForecast(owner: owner, direction: .borrowed, on: "2026-09-15").next.items.map(\.loan), [borrowed.id])
  }
  func testTodayAndYearBoundaryPrepaymentAndFuturePayment() {
    var ledger = Ledger()
    let owner = ledger.people[0].id
    var loan = Loan(owner: owner, person: "李女士", direction: .borrowed, principal: 20000,
      annualRate: 0, months: 2, method: .principal, start: "2026-11-30", firstDue: "2026-12-31")
    loan.payments = [Payment(installment: 2, date: "2027-01-31", principal: 10000, interest: 0)]
    ledger.loans = [loan]
    let result = ledger.loanForecast(owner: owner, direction: .borrowed, on: "2026-12-31")
    XCTAssertEqual(result.current.total, 10000)
    XCTAssertTrue(result.overdue.items.isEmpty)
    XCTAssertEqual(result.next.month, "2027-01")
    XCTAssertEqual(result.next.total, 10000, "Future-dated payments must not reduce today's forecast")
    ledger.loans[0].payments[0].date = "2026-12-30"
    XCTAssertEqual(ledger.loanForecast(owner: owner, direction: .borrowed, on: "2026-12-31").next.total, 0)
  }
  func testLeapMonthEndAndSettledLoans() {
    var ledger = Ledger()
    let owner = ledger.people[0].id
    var loan = Loan(owner: owner, person: "王女士", direction: .lent, principal: 20000,
      annualRate: 0, months: 2, method: .principal, start: "2023-12-31", firstDue: "2024-01-31")
    loan.payments = [Payment(installment: 1, date: "2024-01-31", principal: 10000, interest: 0)]
    ledger.loans = [loan]
    let result = ledger.loanForecast(owner: owner, direction: .lent, on: "2024-02-01")
    XCTAssertEqual(result.current.items.first?.date, "2024-02-29")
    XCTAssertEqual(result.current.total, 10000)
    ledger.loans[0].payments.append(Payment(installment: 2, date: "2024-02-01", principal: 10000, interest: 0))
    let settled = ledger.loanForecast(owner: owner, direction: .lent, on: "2024-02-01")
    XCTAssertEqual(settled.current.total + settled.next.total + settled.overdue.total, 0)
  }
}

extension LoanForecastTests {
  func testOnlyEarliestUnpaidInstallmentIsCurrentAcrossRanges() {
    var ledger = Ledger()
    let owner = ledger.people[0].id
    var loan = Loan(owner: owner, person: "张先生", direction: .lent, principal: 30000,
      annualRate: 12, months: 3, method: .principal, start: "2026-09-01", firstDue: "2026-10-01")
    loan.payments = [Payment(installment: 1, date: "2026-10-01", principal: 5000, interest: 300)]
    ledger.loans = [loan]
    let forecast = ledger.loanForecast(owner: owner, direction: .lent, on: "2026-10-02")
    XCTAssertEqual(forecast.overdue.items.filter(\.isCurrent).map(\.installment), [1])
    XCTAssertTrue(forecast.future.allSatisfy { !$0.isCurrent }, "A range must not promote future installments while an earlier one is unpaid")
    XCTAssertEqual(forecast.next.items.first?.totalInstallments, 3)
    ledger.loans[0].payments.append(Payment(installment: 1, date: "2026-10-02", principal: 5000, interest: 0))
    let settledFirst = ledger.loanForecast(owner: owner, direction: .lent, on: "2026-10-02")
    XCTAssertEqual(settledFirst.future.filter(\.isCurrent).map(\.installment), [2])
  }
  func testContractsStayTogetherAndOnDemandInterestHasOneCurrentPeriod() {
    var ledger = Ledger()
    let owner = ledger.people[0].id
    var monthly = Loan(owner: owner, person: "张先生", direction: .lent, principal: 100000,
      annualRate: 12, months: 1, method: .interestOnly, start: "2026-09-15", firstDue: "2026-10-15")
    monthly.onDemand = true
    let fixed = Loan(owner: owner, person: "张先生", direction: .lent, principal: 20000,
      annualRate: 0, months: 2, method: .principal, start: "2026-09-01", firstDue: "2026-10-10")
    ledger.loans = [monthly, fixed]
    let forecast = ledger.loanForecast(owner: owner, direction: .lent, on: "2026-10-02")
    let future = forecast.periods(for: .twelveMonths).flatMap(\.items)
    XCTAssertEqual(future.filter { $0.loan == monthly.id && $0.isCurrent }.map(\.installment), [1])
    XCTAssertTrue(forecast.unscheduled.first?.isCurrent == true)
    XCTAssertNil(forecast.unscheduled.first?.totalInstallments)
    let group = LoanDueGroup.grouping(future)[0]
    XCTAssertEqual(group.contracts.count, 2)
    XCTAssertTrue(group.contracts.allSatisfy { c in c.items.allSatisfy { $0.loan == c.loan } })
    XCTAssertEqual(group.contracts.reduce(0) { $0 + $1.total }, group.total)
  }
  func testBorrowedForecastClearsExpiredDefaultsAndKeepsManualPartialBalance() {
    var ledger = Ledger()
    let owner = ledger.people[0].id
    var loan = Loan(owner: owner, person: "长期贷款", direction: .borrowed, principal: 240000,
      annualRate: 0, months: 24, method: .principal, start: "2026-08-01", firstDue: "2026-09-01")
    loan.payments = [Payment(installment: 2, date: "2026-09-10", principal: 3000, interest: 0)]
    ledger.loans = [loan]
    let forecast = ledger.loanForecast(owner: owner, direction: .borrowed, on: "2026-09-30")
    XCTAssertEqual(forecast.periods(for: .twoMonths).map(\.total), [0, 7000])
    let year = forecast.periods(for: .twelveMonths)
    XCTAssertEqual(year.count, 12)
    XCTAssertEqual(year.last?.month, "2027-08")
    XCTAssertEqual(year.reduce(0) { $0 + $1.total }, 107000)
    XCTAssertEqual(forecast.periods(for: .all).last?.month, "2028-08")
    XCTAssertEqual(forecast.periods(for: .all).reduce(0) { $0 + $1.total }, 227000)
    XCTAssertEqual(forecast.overdue.total, 0)
    XCTAssertTrue(ledger.loanForecast(owner: owner, direction: .lent).periods(for: .all).isEmpty)
  }
  func testAllRangeRetainsThisMonthsUnpaidFinalInstallmentOnce() {
    var loan = Loan(owner: UUID(), person: "同一人", direction: .lent, principal: 10_000,
      annualRate: 0, months: 1, method: .principal, start: "2026-01-01", firstDue: "2026-02-01")
    loan.receipts = [LentReceipt(installment: 1, received: false)]
    let snapshot = LoanSnapshot(loan: loan, on: "2026-02-10")
    let forecast = LoanForecast(snapshots: [snapshot], direction: .lent, on: snapshot.date)
    XCTAssertTrue(forecast.future.isEmpty)
    XCTAssertEqual(forecast.periods(for: .all).map(\.month), ["2026-02"])
    XCTAssertEqual(forecast.periods(for: .all).flatMap(\.items).count, 1)
    XCTAssertEqual(forecast.current.total, 10_000)
  }

}
