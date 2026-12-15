import XCTest
@testable import LedgerCore
@testable import OneLedger

final class CashBalanceStoreTests: XCTestCase {
  @MainActor func testBatchCreatesAccountsAndUpdatesBalancesWithoutLosingHistoryOrBookScope() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let owner = try XCTUnwrap(store.owner)
    var bank = CashBalanceEntry(); bank.account = "招商银行"; bank.amount = "1200.50"
    var wallet = CashBalanceEntry(); wallet.account = "支付宝"; wallet.name = "零钱"; wallet.amount = "0"
    XCTAssertEqual(try store.saveCashBalances([bank, wallet, CashBalanceEntry()], date: "2026-08-31", owner: owner), 2)
    let original = try XCTUnwrap(store.assets.first { $0.account == "招商银行" })
    XCTAssertEqual(original.name, "余额")
    var update = CashBalanceEntry(asset: original, valuation: store.ledger.latest(original.id))
    update.amount = "1500"; update.note = "工资到账"
    XCTAssertTrue(store.addBook("另一账本"))
    let anotherOwner = try XCTUnwrap(store.owner)
    try store.saveCashBalances([bank], date: "2026-08-31", owner: anotherOwner)
    try store.saveCashBalances([update], date: "2026-09-30", owner: owner)
    let sameDayID = try XCTUnwrap(store.ledger.latest(original.id)).id
    update.amount = "1600"
    try store.saveCashBalances([update], date: "2026-09-30", owner: owner)
    let reopened = LedgerStore(directory: folder)
    XCTAssertEqual(reopened.ledger.assets.count, 3)
    XCTAssertEqual(reopened.ledger.valuations.filter { $0.asset == original.id }.count, 2)
    XCTAssertEqual(reopened.ledger.latest(original.id)?.id, sameDayID)
    XCTAssertEqual(reopened.ledger.latest(original.id)?.value, 160_000)
    XCTAssertEqual(reopened.ledger.latest(original.id)?.note, "工资到账")
    XCTAssertEqual(reopened.ledger.latest(original.id, on: "2026-08-31")?.value, 120_050)
    XCTAssertEqual(reopened.assets.count, 1)
    XCTAssertEqual(reopened.ledger.latest(reopened.assets[0].id)?.value, 120_050)
    try LedgerBackup.capture(reopened.ledger, folder: folder).validate()
  }

  @MainActor func testInvalidRowsAndDuplicatesRejectTheEntireBatch() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let owner = try XCTUnwrap(store.owner)
    var first = CashBalanceEntry(); first.account = "招商银行"; first.amount = "300"
    var invalid = CashBalanceEntry(); invalid.account = "工商银行"; invalid.amount = "-1"
    XCTAssertThrowsError(try store.saveCashBalances([first, invalid], date: "2026-09-30", owner: owner))
    XCTAssertTrue(LedgerStore(directory: folder).assets.isEmpty)
    var duplicate = CashBalanceEntry(); duplicate.account = "招商银行"; duplicate.amount = "500"
    XCTAssertThrowsError(try store.saveCashBalances([first, duplicate], date: "2026-09-30", owner: owner))
    XCTAssertNil(store.error, "The table must report its own validation failure without a second global alert")
    XCTAssertTrue(store.assets.isEmpty)
    XCTAssertTrue(LedgerStore(directory: folder).assets.isEmpty)
    XCTAssertThrowsError(try store.saveCashBalances([CashBalanceEntry()], date: "2026-09-30", owner: owner))
    XCTAssertThrowsError(try store.saveCashBalances([first], date: Day.addMonths(Day.today, 1), owner: owner))
    try store.saveCashBalances([first], date: "2026-09-30", owner: owner)
    let existing = try XCTUnwrap(store.assets.first)
    var stale = CashBalanceEntry(asset: existing, valuation: store.ledger.latest(existing.id)); stale.amount = "100"
    store.deleteAsset(existing.id)
    XCTAssertThrowsError(try store.saveCashBalances([first, stale], date: "2026-09-30", owner: owner))
    XCTAssertTrue(LedgerStore(directory: folder).assets.isEmpty)
  }
}
