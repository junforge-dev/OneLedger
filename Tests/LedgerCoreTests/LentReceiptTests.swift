import XCTest
@testable import LedgerCore

final class LentReceiptTests: XCTestCase {
  func loan() -> Loan {
    Loan(owner: UUID(), person: "张先生", direction: .lent, principal: 120000, annualRate: 12,
      months: 3, method: .principal, start: "2026-08-01", firstDue: "2026-09-01")
  }
  func testDefaultOnlyAfterDueDateAndUnreceivedStaysUnreceived() throws {
    var l = loan()
    XCTAssertEqual(l.remaining(on: "2026-09-01"), 120000)
    XCTAssertEqual(l.remaining(on: "2026-09-02"), 80000)
    XCTAssertEqual(l.outstanding(l.schedule[0], on: "2026-09-02").principal, 0)
    XCTAssertTrue(l.payments.isEmpty, "Default receipt is derived, never a duplicate actual payment")
    l.receipts = [LentReceipt(installment: 1, received: false, deferredDate: "2026-10-15", note: "改期")]
    try l.validate()
    XCTAssertEqual(l.remaining(on: "2026-09-02"), 120000)
    XCTAssertEqual(l.outstanding(l.schedule[0], on: "2027-01-01").principal, 40000)
    l.receipts?[0].received = true
    l.receipts?[0].receivedDate = "2026-10-15"
    XCTAssertEqual(l.outstanding(l.schedule[0], on: "2026-10-14").principal, 40000)
    XCTAssertEqual(l.outstanding(l.schedule[0], on: "2026-10-15").principal, 0)
    let roundTrip = try JSONDecoder().decode(Loan.self, from: JSONEncoder().encode(l))
    XCTAssertEqual(roundTrip.receipts?.first?.note, "改期")
  }
  func testPartialReceiptsAreNotAutomaticallyToppedUpOrDoubleCounted() throws {
    var l = loan()
    l.payments = [Payment(installment: 1, date: "2026-09-01", principal: 10000, interest: 200)]
    XCTAssertEqual(l.outstanding(l.schedule[0], on: "2026-09-02").principal, 30000)
    l.receipts = [LentReceipt(installment: 1, received: true, receivedDate: "2026-09-03")]
    XCTAssertEqual(l.effectivePayments(on: "2026-09-03").reduce(0) { $0 + $1.principal }, 40000)
    XCTAssertEqual(l.outstanding(l.schedule[0], on: "2026-09-03").interest, 0)
    l.receipts?[0].received = false; l.receipts?[0].receivedDate = nil
    XCTAssertEqual(l.outstanding(l.schedule[0], on: "2026-09-03").principal, 30000)
    l.direction = .borrowed; l.receipts = nil; l.payments = []
    XCTAssertEqual(l.remaining(on: "2027-01-01"), 0, "Borrowed dated installments also default to paid after expiry")
  }
  func testDeferralMovesOnlyOneInstallmentAndRemindersCancelWhenReceived() throws {
    var ledger = Ledger()
    var l = loan(); l.owner = ledger.people[0].id
    let remind = Day.date("2026-10-14")!.addingTimeInterval(9 * 3600)
    l.receipts = [LentReceipt(installment: 1, received: false, deferredDate: "2026-10-15", reminderAt: remind)]
    ledger.loans = [l]
    let f = ledger.loanForecast(owner: l.owner, direction: .lent, on: "2026-09-30")
    XCTAssertTrue(f.overdue.items.isEmpty)
    XCTAssertEqual(f.next.items.map(\.date), ["2026-10-01", "2026-10-15"])
    XCTAssertEqual(l.schedule[1].date, "2026-10-01")
    XCTAssertEqual(ledger.lentReminders(after: Day.date("2026-09-30")!).count, 1)
    let stableID = ledger.lentReminders(after: Day.date("2026-09-30")!).first?.id
    XCTAssertEqual(stableID, ledger.lentReminders(after: Day.date("2026-10-01")!).first?.id)
    XCTAssertTrue(ledger.lentReminders(after: remind.addingTimeInterval(1)).isEmpty)
    ledger.loans[0].receipts?[0].received = true
    ledger.loans[0].receipts?[0].receivedDate = "2026-10-01"
    ledger.loans[0].receipts?[0].reminderAt = nil
    XCTAssertTrue(ledger.lentReminders(after: Day.date("2026-10-02")!).isEmpty)
  }
  func testInvalidCorrectionsAndMissingAttachmentsRejected() throws {
    var ledger = Ledger(); var l = loan(); l.owner = ledger.people[0].id
    l.receipts = [LentReceipt(installment: 4, received: false)]
    XCTAssertThrowsError(try l.validate())
    l.receipts = [LentReceipt(installment: 1, received: false, deferredDate: "2026-08-10")]
    XCTAssertThrowsError(try l.validate())
    l.receipts = [LentReceipt(installment: 1, received: false, attachmentSources: ["missing"])]
    ledger.loans = [l]
    XCTAssertThrowsError(try ledger.validate())
    l.receipts = nil; l.direction = .borrowed
    try l.validate()
  }
}
