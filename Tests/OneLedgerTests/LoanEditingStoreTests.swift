import XCTest
@testable import LedgerCore
@testable import OneLedger

final class LoanEditingStoreTests: XCTestCase {
  @MainActor func testEditPersistsOneRecordAndKeepsLatestHistoryAndImages() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let original = Loan(owner: try XCTUnwrap(store.owner), person: "原对象", direction: .lent,
      principal: 120_000, annualRate: 12, months: 12, method: .principal,
      start: "2026-01-01", firstDue: "2026-02-01")
    let bytes = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Wl6YQAAAABJRU5ErkJggg==")!
    let image = folder.appendingPathComponent("test.png")
    try bytes.write(to: image)
    try store.saveLoan(original, attachments: [image])
    var draft = original
    draft.person = "修改对象"; draft.principal = 240_000; draft.note = "新备注"
    // History saved after opening the editor must also survive its save.
    let payment = Payment(installment: 1, date: "2026-02-01", principal: 5_000, interest: 500)
    let receipt = LentReceipt(installment: 2, received: false, deferredDate: "2026-04-01", note: "延期")
    XCTAssertTrue(store.update { $0.loans[0].payments = [payment]; $0.loans[0].receipts = [receipt] })
    try store.saveLoan(draft, attachments: [image], editing: true)
    let reopened = LedgerStore(directory: folder)
    XCTAssertEqual(reopened.loans.count, 1)
    let saved = try XCTUnwrap(reopened.loans.first)
    XCTAssertEqual(saved.id, original.id)
    XCTAssertEqual(saved.person, "修改对象")
    XCTAssertEqual(saved.note, "新备注")
    XCTAssertEqual(saved.principal, 240_000)
    XCTAssertEqual(saved.payments, [payment])
    XCTAssertEqual(saved.receipts, [receipt])
    XCTAssertEqual(saved.attachmentSources, [LedgerBackup.hash(bytes)])
    XCTAssertEqual(reopened.ledger.sources.count, 1)
    try LedgerBackup.capture(reopened.ledger, folder: folder).validate()

    var editedPayment = payment
    editedPayment.principal = 6_000
    XCTAssertTrue(reopened.update { try $0.loans[0].replacePayment(editedPayment) })
    XCTAssertEqual(LedgerStore(directory: folder).loans[0].payments, [editedPayment])
  }

  @MainActor func testInvalidEditLeavesDatabaseUntouchedAndDeletedRecordIsNotRecreated() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    var original = Loan(owner: try XCTUnwrap(store.owner), person: "借入对象", direction: .borrowed,
      principal: 120_000, annualRate: 12, months: 12, method: .principal,
      start: "2026-01-01", firstDue: "2026-02-01")
    original.payments = [Payment(installment: 12, date: "2026-03-01", principal: 5_000, interest: 100)]
    try store.saveLoan(original, attachments: [])
    var draft = original; draft.months = 6
    XCTAssertThrowsError(try store.saveLoan(draft, attachments: [], editing: true))
    XCTAssertNil(store.error)
    XCTAssertEqual(store.loans, [original])
    XCTAssertEqual(LedgerStore(directory: folder).loans, [original])
    XCTAssertTrue(store.update { $0.loans.removeAll() })
    XCTAssertThrowsError(try store.saveLoan(original, attachments: [], editing: true))
    XCTAssertTrue(store.loans.isEmpty)
    XCTAssertTrue(LedgerStore(directory: folder).loans.isEmpty)
  }
}
