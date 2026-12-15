import XCTest
@testable import LedgerCore

final class OnDemandInterestTests: XCTestCase {
  private func loan(owner: UUID = UUID()) -> Loan {
    var loan = Loan(owner: owner, person: "张先生", direction: .lent, principal: 3_650_000,
      annualRate: 12, months: 12, method: .interestOnly, start: "2026-01-01", firstDue: "2026-02-01")
    loan.onDemand = true
    return loan
  }
  func testMonthlyInterestDefaultsToReceivedWhileUndatedPrincipalStaysSeparate() throws {
    var ledger = Ledger(); let loan = loan(owner: ledger.people[0].id)
    try loan.validate()
    ledger.loans = [loan]
    let forecast = ledger.loanForecast(owner: loan.owner, direction: .lent, on: "2026-02-02")
    XCTAssertEqual(forecast.unscheduled.map(\.installment), [0])
    XCTAssertEqual(forecast.unscheduled.first?.principal, loan.principal)
    XCTAssertEqual(forecast.unscheduled.first?.interest, 0)
    XCTAssertEqual(forecast.overdue.interest, 0)
    XCTAssertEqual(forecast.next.interest, 36_500)
    XCTAssertEqual(forecast.next.principal, 0)
    XCTAssertEqual(loan.effectivePayments(on: "2026-02-02").count, 1)
    XCTAssertEqual(loan.remaining(on: "2028-02-02"), loan.principal)
    XCTAssertEqual(loan.schedule(on: "2028-02-02").filter { $0.number > 0 }.last?.date, "2029-02-01")
    XCTAssertTrue(try JSONDecoder().decode(Loan.self, from: JSONEncoder().encode(loan)).hasMonthlyOnDemandInterest)
  }
  func testCurrentActionPrioritizesMonthlyInterestAndKeepsPrincipalCallable() throws {
    var loan = loan()
    let current = loan.currentInstallment(on: "2026-02-02")
    XCTAssertEqual(current?.id, 2)
    XCTAssertEqual(current?.principal, 0)
    XCTAssertEqual(current?.interest, 36_500)
    XCTAssertEqual(loan.pendingInstallments(on: "2026-02-02").first { $0.unscheduled }?.principal, loan.principal)
    loan.payments = [Payment(installment: 1, date: "2026-02-02", principal: 0, interest: 10_000)]
    XCTAssertEqual(loan.currentInstallment(on: "2026-02-02")?.interest, 26_500)
    loan.payments.append(Payment(installment: 1, date: "2026-02-02", principal: 0, interest: 26_500))
    XCTAssertEqual(loan.currentInstallment(on: "2026-02-02")?.id, 2)
    loan.method = .lumpSum; loan.payments = []
    XCTAssertTrue(loan.currentInstallment(on: "2026-02-02")?.unscheduled == true)
    XCTAssertEqual(loan.currentInstallment(on: "2026-02-02")?.principal, loan.principal)
  }
  func testPartialPrincipalReturnProratesMonthAndReducesFollowingInterest() throws {
    var loan = loan()
    loan.payments = [Payment(installment: 0, date: "2026-01-16", principal: 1_825_000, interest: 0)]
    try loan.validate()
    let schedule = loan.schedule(on: "2026-01-20")
    XCTAssertEqual(schedule.first?.interest, 27_081)
    XCTAssertEqual(schedule.first { $0.number == 2 }?.interest, 18_250)
    XCTAssertEqual(loan.remaining(on: "2026-01-20"), 1_825_000)
    XCTAssertEqual(loan.remaining(on: "2026-01-10"), 3_650_000)
    XCTAssertEqual(loan.schedule(on: "2026-01-10").first?.interest, 36_500, "Future repayments must not change historical plans")
  }
  func testFullReturnFreezesFinalInterestAndInterestMustBePaidBeforeClosure() throws {
    var loan = loan()
    loan.payments = [
      Payment(installment: 0, date: "2026-01-16", principal: 1_825_000, interest: 0),
      Payment(installment: 1, date: "2026-02-01", principal: 0, interest: 27_081),
      Payment(installment: 0, date: "2026-02-16", principal: 1_825_000, interest: 0),
    ]
    try loan.validate()
    let schedule = loan.schedule(on: "2026-09-01")
    XCTAssertEqual(schedule.map(\.number), [1, 2, 0])
    XCTAssertEqual(schedule[1].date, "2026-02-16")
    XCTAssertEqual(schedule[1].interest, 9_777)
    XCTAssertEqual(loan.remaining(), 0)
    XCTAssertFalse(LoanSnapshot(loan: loan, on: "2026-02-16").closed, "Final interest is still due on the settlement day")
    XCTAssertTrue(LoanSnapshot(loan: loan, on: "2026-02-17").closed, "Past final interest defaults to received")
    loan.payments.append(Payment(installment: 2, date: "2026-02-16", principal: 0, interest: 9_777))
    try loan.validate(); XCTAssertTrue(loan.closed)
    XCTAssertEqual(loan.schedule(on: "2027-12-01")[1].interest, 9_777)
  }
  func testInvalidMixedAndExcessPaymentsAreRejectedAndFixedContractsUnchanged() throws {
    var loan = loan()
    loan.payments = [Payment(installment: 1, date: "2026-02-01", principal: 1, interest: 0)]
    XCTAssertThrowsError(try loan.validate())
    loan.payments = [Payment(installment: 0, date: "2026-02-01", principal: 1, interest: 1)]
    XCTAssertThrowsError(try loan.validate())
    loan.payments = [Payment(installment: 0, date: "2026-02-01", principal: loan.principal, interest: 0),
                     Payment(installment: 0, date: "2026-02-02", principal: 1, interest: 0)]
    XCTAssertThrowsError(try loan.validate())
    loan.payments = []; loan.onDemand = false
    try loan.validate()
    XCTAssertEqual(loan.schedule.count, 12)
    XCTAssertEqual(loan.schedule.last?.principal, loan.principal)
    loan.onDemand = true; loan.method = .annuity
    XCTAssertThrowsError(try loan.validate())
  }
  func testForecastGroupsSeveralContractsByTrimmedPersonWithoutDroppingInstallments() {
    let a = UUID(), b = UUID()
    let items = [LoanDue(loan: a, person: " 张先生 ", installment: 2, date: "2026-11-01", principal: 10, interest: 20),
                 LoanDue(loan: b, person: "张先生", installment: 1, date: "2026-10-01", principal: 30, interest: 40),
                 LoanDue(loan: a, person: "张先生", installment: 1, date: "2026-10-15", principal: 50, interest: 60),
                 LoanDue(loan: UUID(), person: "李女士", installment: 1, date: "2026-10-01", principal: 70, interest: 80)]
    let groups = LoanDueGroup.grouping(items)
    let group = groups.first { $0.person == "张先生" }!
    XCTAssertEqual(groups.count, 2); XCTAssertEqual(group.loanCount, 2)
    XCTAssertEqual(group.items.count, 3); XCTAssertEqual(group.total, 210)
    XCTAssertEqual(group.items.map(\.date), ["2026-10-01", "2026-10-15", "2026-11-01"])
    XCTAssertEqual(groups.reduce(0) { $0 + $1.total }, items.reduce(0) { $0 + $1.total })
  }
}

extension OnDemandInterestTests {
  func testPersonBalancesKeepBothDirectionsSeparateAndIncludeAccruedOpenInterest() throws {
    var ledger = Ledger(); let owner = ledger.people[0].id
    var lent = loan(owner: owner)
    lent.payments = [Payment(installment: 0, date: "2026-01-16", principal: 1_825_000, interest: 0)]
    var borrowed = Loan(owner: owner, person: " 张先生 ", direction: .borrowed, principal: 100_000,
      annualRate: 12, months: 2, method: .interestOnly, start: "2026-01-01", firstDue: "2026-02-01")
    borrowed.payments = [Payment(installment: 1, date: "2026-02-01", principal: 0, interest: 1_000)]
    var otherBook = borrowed; otherBook.id = UUID(); otherBook.owner = UUID()
    var future = borrowed; future.id = UUID(); future.person = "尚未起息"; future.start = "2026-12-01"; future.firstDue = "2027-01-01"; future.payments = []
    ledger.loans = [lent, borrowed, otherBook, future]
    let balance = ledger.counterpartyBalances(owner: owner, on: "2026-02-02")
    XCTAssertEqual(balance.count, 1)
    XCTAssertEqual(balance[0].person, "张先生")
    XCTAssertEqual(balance[0].lentPrincipal, 1_825_000)
    XCTAssertEqual(balance[0].lentInterest, 652, "January defaults to received; only elapsed February interest remains")
    XCTAssertEqual(balance[0].payable, 101_000)
    XCTAssertEqual(balance[0].receivable, 1_825_652)
    XCTAssertEqual(ledger.counterpartyBalances(owner: nil, on: "2026-02-02")[0].payable, 202_000)
    lent.payments.append(Payment(installment: 1, date: "2026-02-01", principal: 0, interest: 27_081))
    XCTAssertEqual(lent.balanceDue(on: "2026-02-02").interest, 652)
    try lent.validate()
  }
}
