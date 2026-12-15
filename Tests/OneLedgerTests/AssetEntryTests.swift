import XCTest
@testable import LedgerCore
@testable import OneLedger

final class AssetEntryTests: XCTestCase {
  @MainActor func testManualMonthlyUpdateReusesHoldingAndProtectsClassificationAndHistory() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let store = LedgerStore(directory: folder); defer { try? FileManager.default.removeItem(at: folder) }
    let owner = try XCTUnwrap(store.owner)
    var input = AssetInput(owner: owner, kind: .fund, account: "支付宝", name: "科技A", code: "123456",
      category: "消费", amount: "100", gain: "10", date: "2026-08-31")
    try store.saveAssetInput(input, month: "2026-08")
    let original = try XCTUnwrap(store.assets.first)
    input.date = "2026-09-30"; input.amount = "200"; input.code = ""; input.category = "待分类"
    try store.saveAssetInput(input, month: "2026-09")
    XCTAssertEqual(store.assets.count, 1); XCTAssertEqual(store.assets.first?.id, original.id)
    XCTAssertEqual(store.assets.first?.code, "123456"); XCTAssertEqual(store.assets.first?.category, "消费")
    XCTAssertEqual(store.ledger.valuation(original.id, in: "2026-09")?.holdingCost, 19000)
    XCTAssertEqual(store.ledger.valuation(original.id, in: "2026-08")?.value, 10000)
    XCTAssertNil(store.ledger.valuation(original.id, in: "2026-09")?.source)
    XCTAssertThrowsError(try store.saveAssetInput(input, month: "2026-08"))
    input.amount = "200.001"
    XCTAssertThrowsError(try store.saveAssetInput(input, month: "2026-09"))
    input.amount = "200"; try store.createBook("其他账本")
    XCTAssertThrowsError(try store.saveAssetInput(input, month: "2026-09"))
    XCTAssertEqual(store.ledger.valuations.count, 2)
  }
  @MainActor func testPensionRenameReplacesDeletedMonthlyPlaceholderAndKeepsHistory() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let owner = try XCTUnwrap(store.owner)
    let placeholder = Asset(owner: owner, account: "招行", name: "个人养老金", kind: .pension)
    let active = Asset(owner: owner, account: "支付宝", name: "个人养老金", kind: .pension)
    let otherBook = Person(name: "其他账本")
    let foreign = Asset(owner: otherBook.id, account: "招行", name: "个人养老金", kind: .pension)
    let hash = String(repeating: "a", count: 64)
    try store.performUpdate { ledger in
      ledger.people.append(otherBook)
      ledger.assets = [placeholder, active, foreign]
      ledger.sources = [ImportSource(id: hash, file: hash + ".png", rawText: "测试原图")]
      ledger.putPension(PensionSnapshot(asset: placeholder.id, date: "2026-08-31", total: 10000,
        gain: 0, cash: 10000, holdings: []))
      ledger.putPension(PensionSnapshot(asset: active.id, date: "2026-09-30", total: 20000,
        gain: 1000, cash: 20000, holdings: [], source: hash))
      ledger.pensionMovements = [PensionMovement(asset: active.id, date: "2026-09-01", kind: .deposit, amount: 10000)]
      ledger.confirmations = [MonthConfirmation(asset: active.id, month: "2026-09")]
      ledger.flows = [InvestmentFlow(asset: active.id, date: "2026-09-01", kind: .buy, amount: 10000)]
    }
    try store.removeMonthlyAsset(placeholder.id, month: "2026-08")
    XCTAssertTrue(store.assets.contains { $0.id == placeholder.id })
    let before = store.ledger
    let input = AssetInput(existing: active.id, owner: owner, kind: .pension, account: "招行",
      name: "个人养老金", amount: "220", gain: "20", date: "2026-09-30")
    try store.saveAssetInput(input, month: "2026-09")
    XCTAssertEqual(store.assets.count, 1)
    XCTAssertEqual(store.assets.first?.id, active.id)
    XCTAssertEqual(store.assets.first?.account, "招行")
    XCTAssertTrue(store.ledger.assets.contains(foreign))
    XCTAssertEqual(store.ledger.pensionSnapshots, before.pensionSnapshots)
    XCTAssertEqual(store.ledger.pensionMovements, before.pensionMovements)
    XCTAssertEqual(store.ledger.flows, before.flows)
    XCTAssertEqual(store.ledger.confirmations, before.confirmations)
    XCTAssertEqual(store.ledger.sources, before.sources)
    XCTAssertEqual(store.ledger.screenshots(owner: owner, month: "2026-09").map(\.source), [hash])
    let reopened = LedgerStore(directory: folder)
    XCTAssertEqual(reopened.ledger.assets, store.ledger.assets)
    XCTAssertEqual(reopened.ledger.valuation(active.id, in: "2026-09")?.value, 22000)
    XCTAssertEqual(reopened.ledger.pensionSnapshots, before.pensionSnapshots)
  }
  @MainActor func testPensionRenameDoesNotRemoveAccountsWithAnyHistory() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let owner = try XCTUnwrap(store.owner)
    let target = Asset(owner: owner, account: "招行", name: "个人养老金", kind: .pension)
    let active = Asset(owner: owner, account: "支付宝", name: "个人养老金", kind: .pension)
    for kind in 0..<5 {
      var ledger = Ledger()
      ledger.people = store.ledger.people
      ledger.assets = [target, active]
      switch kind {
      case 0: ledger.put(Valuation(asset: target.id, date: "2026-08-31", value: 10000))
      case 1: ledger.flows = [InvestmentFlow(asset: target.id, date: "2026-08-01", kind: .buy, amount: 10000)]
      case 2: ledger.confirmations = [MonthConfirmation(asset: target.id, month: "2026-08")]
      case 3: ledger.pensionSnapshots = [PensionSnapshot(asset: target.id, date: "2026-08-31", total: 10000, gain: 0, cash: 10000, holdings: [])]
      default: ledger.pensionMovements = [PensionMovement(asset: target.id, date: "2026-08-01", kind: .deposit, amount: 10000)]
      }
      try store.performUpdate { $0 = ledger }
      let before = store.ledger
      let input = AssetInput(existing: active.id, owner: owner, kind: .pension, account: "招行",
        name: "个人养老金", amount: "220", date: "2026-09-30")
      XCTAssertThrowsError(try store.saveAssetInput(input, month: "2026-09")) { error in
        XCTAssertTrue(error.localizedDescription.contains("已有记录"))
      }
      XCTAssertEqual(store.ledger.assets, before.assets)
      XCTAssertEqual(store.ledger.valuations, before.valuations)
      XCTAssertEqual(store.ledger.pensionSnapshots, before.pensionSnapshots)
      XCTAssertEqual(store.ledger.pensionMovements, before.pensionMovements)
      let disk = try Database(url: folder.appendingPathComponent("ledger.sqlite")).load()
      XCTAssertEqual(disk.assets, before.assets)
      XCTAssertEqual(disk.valuations, before.valuations)
    }
  }

}
