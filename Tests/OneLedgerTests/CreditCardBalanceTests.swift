import XCTest
import LedgerCore
@testable import OneLedger

final class CreditCardBalanceTests: XCTestCase {
  @MainActor func testOptionalBillingDaysPersistEditClearAndMonthlyBalanceNeverCarriesForward() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let owner = try XCTUnwrap(store.owner)
    var input = AssetInput(owner: owner, kind: .debt, account: "测试银行", name: "尾号 1234",
      amount: "1250.50", date: "2026-09-30", creditCardAccount: CreditCardAccount())
    try store.saveAssetInput(input, month: "2026-09")
    let card = try XCTUnwrap(store.assets.first)
    XCTAssertNotNil(card.creditCardAccount)
    XCTAssertNil(card.creditCardAccount?.statementDay)
    XCTAssertNil(card.creditCardAccount?.repaymentDay)
    XCTAssertEqual(store.ledger.valuation(card.id, in: "2026-09")?.value, 125050)
    XCTAssertNil(store.ledger.valuation(card.id, in: "2026-10"))
    XCTAssertEqual(store.ledger.valuations.first?.note, "")
    XCTAssertTrue(store.ledger.loans.isEmpty, "An uninstalmented balance does not create a loan repayment schedule")
    input.existing = card.id
    input.creditCardAccount = CreditCardAccount(statementDay: 31, repaymentDay: 10)
    try store.saveAssetInput(input, month: "2026-09")
    let reopened = LedgerStore(directory: folder)
    XCTAssertEqual(reopened.assets.first?.creditCardAccount, input.creditCardAccount)
    input.creditCardAccount = CreditCardAccount(repaymentDay: 20)
    input.amount = "0"
    try store.saveAssetInput(input, month: "2026-09")
    XCTAssertNil(store.assets.first?.creditCardAccount?.statementDay)
    XCTAssertEqual(store.assets.first?.creditCardAccount?.repaymentDay, 20)
    XCTAssertEqual(store.ledger.valuation(card.id, in: "2026-09")?.value, 0)
    XCTAssertEqual(store.assets.count, 1)
    input.creditCardAccount = CreditCardAccount(statementDay: 32)
    XCTAssertThrowsError(try store.saveAssetInput(input, month: "2026-09"))
    XCTAssertEqual(store.assets.first?.creditCardAccount?.repaymentDay, 20)
    try store.removeMonthlyAsset(card.id, month: "2026-09")
    XCTAssertNil(store.ledger.valuation(card.id, in: "2026-09"))
    XCTAssertEqual(store.assets.first?.creditCardAccount?.repaymentDay, 20)
  }

  func testLegacyAssetsDecodeWithoutCardAndInvalidMetadataIsRejected() throws {
    var ledger = Ledger()
    var asset = Asset(owner: ledger.people[0].id, account: "银行", name: "信用卡", kind: .debt)
    let data = try JSONEncoder().encode(asset)
    XCTAssertNil(try JSONDecoder().decode(Asset.self, from: data).creditCardAccount)
    for value in [0, -1, 32] {
      asset.creditCardAccount = CreditCardAccount(repaymentDay: value)
      ledger.assets = [asset]
      XCTAssertThrowsError(try ledger.validate())
    }
    asset.creditCardAccount = CreditCardAccount(statementDay: 1)
    asset.kind = .cash; ledger.assets = [asset]
    XCTAssertThrowsError(try ledger.validate())
  }
  @MainActor func testCardNameIsOptionalWhileBankAndOtherAssetNamesRemainRequired() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let owner = try XCTUnwrap(store.owner)
    var input = AssetInput(owner: owner, kind: .debt, account: "测试银行", name: "  ",
      amount: "123,456.78", date: "2026-09-30", creditCardAccount: CreditCardAccount())
    try store.saveAssetInput(input, month: "2026-09")
    let card = try XCTUnwrap(store.assets.first)
    XCTAssertEqual(card.name, "信用卡")
    XCTAssertEqual(store.ledger.valuation(card.id, in: "2026-09")?.value, 12_345_678)
    XCTAssertEqual(store.ledger.valuations.first?.note, "")
    input.amount = "2,345.67"
    try store.saveAssetInput(input, month: "2026-09")
    XCTAssertEqual(store.assets.count, 1)
    XCTAssertEqual(store.assets.first?.id, card.id)
    input.existing = card.id; input.name = "尾号 5678"
    try store.saveAssetInput(input, month: "2026-09")
    input.name = ""
    try store.saveAssetInput(input, month: "2026-09")
    XCTAssertEqual(store.assets.first?.name, "信用卡")
    input.account = " "
    XCTAssertThrowsError(try store.saveAssetInput(input, month: "2026-09"))
    input.existing = nil; input.account = "测试银行"; input.kind = .cash; input.creditCardAccount = nil
    XCTAssertThrowsError(try store.saveAssetInput(input, month: "2026-09"))
  }

}
