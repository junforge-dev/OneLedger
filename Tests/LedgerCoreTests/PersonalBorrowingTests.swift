import XCTest
@testable import LedgerCore

final class PersonalBorrowingTests: XCTestCase {
  private func personal() -> Loan {
    var loan = Loan(owner: UUID(), person: "王先生", direction: .borrowed, principal: 1_000_000,
      annualRate: 0, months: 1, method: .lumpSum, start: "2026-01-01", firstDue: "2026-12-31")
    loan.personalBorrowing = true
    return loan
  }

  func testFixedAgreementPartialRepaymentAndNextMonthForecast() throws {
    var loan = personal()
    loan.agreedInterest = 50_000
    loan.payments = [Payment(installment: 1, date: "2026-03-01", principal: 200_000, interest: 10_000)]
    try loan.validate()
    let snapshot = LoanSnapshot(loan: loan, on: "2026-11-01")
    XCTAssertEqual(snapshot.balance.principal, 800_000)
    XCTAssertEqual(snapshot.paidPrincipal, 200_000)
    XCTAssertEqual(snapshot.paidInterest, 10_000)
    XCTAssertEqual(snapshot.pending.first?.interest, 40_000)
    XCTAssertEqual(snapshot.unpaidDueInterest, 0, "Future interest stays separate from the current balance")
    let forecast = LoanForecast(snapshots: [snapshot], direction: .borrowed, on: "2026-11-01")
    XCTAssertEqual(forecast.current.total, 0)
    XCTAssertEqual(forecast.next.total, 840_000)
    var draft = loan
    draft.firstDue = "2027-01-31"
    let revised = try loan.revisingTerms(with: draft)
    XCTAssertEqual(revised.agreedInterest, 50_000)
    XCTAssertEqual(revised.payments, loan.payments)
    XCTAssertEqual(revised.schedule.first?.interest, 50_000, "An agreed amount is not annualized or changed by date edits")
    loan.payments.append(Payment(installment: 1, date: "2026-12-01", principal: 800_000, interest: 40_000))
    try loan.validate()
    XCTAssertTrue(LoanSnapshot(loan: loan, on: "2026-12-02").closed)
  }

  func testAnnualInterestAndOnDemandPrincipalRetainExistingRules() throws {
    var loan = personal()
    loan.annualRate = 12
    loan.firstDue = "2027-01-01"
    try loan.validate()
    XCTAssertEqual(loan.schedule.first?.interest, 120_000)
    loan.onDemand = true
    loan.annualRate = 0
    let snapshot = LoanSnapshot(loan: loan, on: "2027-02-01")
    XCTAssertEqual(snapshot.balance.principal, loan.principal, "No-date callable principal is never assumed repaid")
    XCTAssertEqual(snapshot.paidTotal, 0)
    loan.onDemand = false
    XCTAssertTrue(LoanSnapshot(loan: loan, on: "2027-02-01").closed, "Dated personal loans follow the user's existing default-paid rule")
  }

  func testLegacyDecodeAndPersonalAgreementRoundTrip() throws {
    var loan = personal()
    loan.personalBorrowing = nil
    let legacy = try JSONDecoder().decode(Loan.self, from: JSONEncoder().encode(loan))
    XCTAssertFalse(legacy.isPersonalBorrowing)
    XCTAssertNil(legacy.agreedInterest)
    loan.personalBorrowing = true
    loan.agreedInterest = 25_000
    let decoded = try JSONDecoder().decode(Loan.self, from: JSONEncoder().encode(loan))
    XCTAssertEqual(decoded, loan)
    try decoded.validate()
    XCTAssertEqual(decoded.note, "")
  }

  func testInvalidAgreementsAreRejected() throws {
    var loan = personal()
    loan.agreedInterest = -1
    XCTAssertThrowsError(try loan.validate())
    loan.agreedInterest = loan.principal + 1
    XCTAssertThrowsError(try loan.validate())
    loan.agreedInterest = 100
    loan.annualRate = 6
    XCTAssertThrowsError(try loan.validate())
    loan.annualRate = 0
    loan.method = .interestOnly
    XCTAssertThrowsError(try loan.validate())
    loan.method = .lumpSum
    loan.direction = .lent
    XCTAssertThrowsError(try loan.validate())
    loan.direction = .borrowed
    loan.creditCard = CreditCardInstallment(totalFee: 0)
    XCTAssertThrowsError(try loan.validate())
  }
}
