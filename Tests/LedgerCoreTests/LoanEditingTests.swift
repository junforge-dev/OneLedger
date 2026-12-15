import XCTest
@testable import LedgerCore

final class LoanEditingTests: XCTestCase {
  private func loan(direction: LoanDirection = .borrowed) -> Loan {
    Loan(owner: UUID(), person: "原对象", direction: direction, principal: 120_000,
      annualRate: 12, months: 12, method: .principal, start: "2026-01-01", firstDue: "2026-02-01")
  }

  func testTermEditPreservesIdentityHistoryAndRecalculatesSchedule() throws {
    for direction in LoanDirection.allCases {
      var original = loan(direction: direction)
      original.payments = [Payment(installment: 1, date: "2026-02-01", principal: 5_000, interest: 500)]
      original.attachmentSources = ["original-image"]
      if direction == .lent {
        original.receipts = [LentReceipt(installment: 2, received: false,
          deferredDate: "2026-04-01", note: "延期约定", attachmentSources: ["receipt-image"],
          reminderAt: Day.date("2026-03-31"))]
      }
      var draft = loan()
      draft.person = "新对象"; draft.principal = 240_000; draft.annualRate = 6
      draft.firstDue = "2026-02-15"; draft.note = "修改用途"
      let revised = try original.revisingTerms(with: draft)
      XCTAssertEqual(revised.id, original.id)
      XCTAssertEqual(revised.owner, original.owner)
      XCTAssertEqual(revised.direction, direction)
      XCTAssertEqual(revised.payments, original.payments)
      XCTAssertEqual(revised.receipts, original.receipts)
      XCTAssertEqual(revised.attachmentSources, original.attachmentSources)
      XCTAssertEqual(revised.person, "新对象")
      XCTAssertEqual(revised.note, "修改用途")
      XCTAssertEqual(revised.schedule[0].date, "2026-02-15")
      XCTAssertEqual(revised.schedule[0].principal, 20_000)
      XCTAssertEqual(revised.schedule[0].interest, 1_200)
      XCTAssertEqual(revised.remaining(on: "2026-02-15"), 235_000)
    }
  }

  func testIncompatibleTermsRejectInsteadOfDroppingHistory() throws {
    var original = loan()
    original.payments = [Payment(installment: 12, date: "2026-03-01", principal: 8_000, interest: 100)]
    var draft = original
    draft.months = 6
    XCTAssertThrowsError(try original.revisingTerms(with: draft))
    draft = original; draft.principal = 60_000
    XCTAssertThrowsError(try original.revisingTerms(with: draft))
    draft = original; draft.start = "2026-03-02"; draft.firstDue = "2026-04-02"
    XCTAssertThrowsError(try original.revisingTerms(with: draft))
    var lent = loan(direction: .lent)
    lent.receipts = [LentReceipt(installment: 12, received: false, note: "保留本期")]
    draft = lent; draft.months = 6
    XCTAssertThrowsError(try lent.revisingTerms(with: draft))
    XCTAssertEqual(lent.receipts?.first?.installment, 12)
  }

  func testCardAndOnDemandEditsRetainPayments() throws {
    var card = loan()
    card.annualRate = 0
    card.creditCard = CreditCardInstallment(totalFee: 1_200)
    card.payments = [Payment(installment: 1, date: "2026-02-01", principal: 10_000, interest: 100)]
    var draft = card
    draft.creditCard?.totalFee = 2_400
    let revised = try card.revisingTerms(with: draft)
    XCTAssertEqual(revised.payments, card.payments)
    XCTAssertEqual(revised.schedule[0].interest, 200)
    XCTAssertEqual(revised.outstanding(revised.schedule[0], on: "2026-02-15").interest, 100)

    var single = loan()
    single.method = .lumpSum; single.months = 1; single.onDemand = true
    single.payments = [Payment(installment: 1, date: "2026-02-01", principal: 20_000, interest: 0)]
    draft = single; draft.person = "修正对象"; draft.annualRate = 6
    let onDemand = try single.revisingTerms(with: draft)
    XCTAssertTrue(onDemand.isOnDemand)
    XCTAssertEqual(onDemand.remaining(on: "2026-02-15"), 100_000)
    XCTAssertLessThan(onDemand.schedule(on: "2026-09-30")[0].interest, single.schedule(on: "2026-09-30")[0].interest)
  }

  func testPaymentEditReplacesByIDAndRejectsInvalidChangesAtomically() throws {
    var original = loan()
    let first = Payment(installment: 1, date: "2026-02-01", principal: 5_000, interest: 500)
    let other = Payment(installment: 1, date: "2026-02-02", principal: 2_000, interest: 200)
    original.payments = [first, other]
    var edited = first
    edited.principal = 6_000; edited.interest = 600; edited.date = "2026-02-03"
    try original.replacePayment(edited)
    XCTAssertEqual(original.payments, [edited, other])
    XCTAssertEqual(original.outstanding(original.schedule[0], on: "2026-02-15").principal, 2_000)
    XCTAssertEqual(original.remaining(on: "2026-02-15"), 112_000)
    let before = original
    edited.principal = 9_000
    XCTAssertThrowsError(try original.replacePayment(edited))
    XCTAssertEqual(original, before)
    edited = first; edited.installment = 13
    XCTAssertThrowsError(try original.replacePayment(edited))
    edited = first; edited.date = "2025-12-31"
    XCTAssertThrowsError(try original.replacePayment(edited))
    edited = first; edited.id = UUID()
    XCTAssertThrowsError(try original.replacePayment(edited))
    XCTAssertEqual(original, before)
  }
}
