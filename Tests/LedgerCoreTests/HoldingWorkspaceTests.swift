import XCTest
@testable import LedgerCore

final class HoldingWorkspaceTests: XCTestCase {
  func testGroupByAccountAndDirectionWithoutCarryingMonthOrInventingCost() throws {
    var ledger = Ledger(); let owner = ledger.people[0].id
    let a = Asset(owner: owner, account: "支付宝", name: "科技A", code: "123456", kind: .fund, category: "科技")
    let b = Asset(owner: owner, account: "招行", name: "科技A", code: "123456", kind: .fund, category: "科技")
    let old = Asset(owner: owner, account: "招行", name: "债券A", kind: .fund, category: "债券")
    ledger.assets = [a,b,old]
    ledger.put(Valuation(asset: a.id, date: "2026-09-30", value: 10000, gain: 1000))
    ledger.put(Valuation(asset: b.id, date: "2026-09-30", value: 20000))
    ledger.put(Valuation(asset: old.id, date: "2026-08-31", value: 30000, gain: 0))
    let grouped = ledger.holdingSummaries(ledger.assets, in: "2026-09", on: "2026-09-30")
    XCTAssertEqual(grouped.count, 1); XCTAssertEqual(grouped.first?.value, 30000)
    XCTAssertNil(grouped.first?.cost); XCTAssertNil(grouped.first?.gain)
    XCTAssertEqual(ledger.holdingSummaries(ledger.assets, in: "2026-09", on: "2026-09-30", grouping: .account).count, 2)
    XCTAssertEqual(ledger.holdingSummaries(ledger.assets, in: "2026-09", on: "2026-09-30", grouping: .category).map(\.name), ["科技"])
    XCTAssertTrue(ledger.holdingSummaries(ledger.assets, in: "2026-10", on: "2026-10-01").isEmpty)
    XCTAssertFalse(ledger.hasRecords(in: "2026-10", owner: owner))
  }
  func testAddingCodePreservesIDHistoryAndManualClassification() throws {
    var ledger = Ledger(); let owner = ledger.people[0].id
    let asset = Asset(owner: owner, account: "支付宝", name: "科技 A", kind: .fund, category: "消费")
    ledger.assets = [asset]; ledger.put(Valuation(asset: asset.id, date: "2026-08-31", value: 10000))
    let incoming = Asset(owner: owner, account: "支付宝", name: "科技A", code: "123456", kind: .fund, category: "科技")
    _ = try ledger.applyImport([ImportRecord(asset: incoming, valuation: Valuation(asset: incoming.id, date: "2026-09-30", value: 20000))], replacingMonth: true)
    XCTAssertEqual(ledger.assets.count, 1); XCTAssertEqual(ledger.assets[0].id, asset.id)
    XCTAssertEqual(ledger.assets[0].code, "123456"); XCTAssertEqual(ledger.assets[0].category, "消费")
    XCTAssertEqual(Set(ledger.valuations.map(\.asset)), [asset.id])
    XCTAssertEqual(ledger.valuation(asset.id, in: "2026-08")?.value, 10000)
    var another = incoming; another.account = "招行"
    XCTAssertNil(try ledger.matchingAsset(another))
    another.account = "支付宝"; another.code = "654321"
    XCTAssertNil(try ledger.matchingAsset(another))
    XCTAssertEqual(try ledger.matchingAsset(asset)?.id, asset.id)
  }
  func testAmbiguousNamesRequireCodeRatherThanMergingDifferentShares() throws {
    var ledger = Ledger(); let owner = ledger.people[0].id
    ledger.assets = ["123456", "654321"].map { Asset(owner: owner, account: "支付宝", name: "同名基金", code: $0, kind: .fund) }
    XCTAssertThrowsError(try ledger.matchingAsset(Asset(owner: owner, account: "支付宝", name: "同名基金", kind: .fund)))
  }
}

extension HoldingWorkspaceTests {
  func testCodeFilledWithinBatchStillDetectsConflictingAmountsAtomically() throws {
    var ledger = Ledger(); let owner = ledger.people[0].id
    let unnamed = Asset(owner: owner, account: "支付宝", name: "科技A", kind: .fund)
    let coded = Asset(owner: owner, account: "支付宝", name: "科技A", code: "123456", kind: .fund)
    let first = ImportRecord(asset: unnamed, valuation: Valuation(asset: unnamed.id, date: "2026-09-30", value: 10000))
    let second = ImportRecord(asset: coded, valuation: Valuation(asset: coded.id, date: "2026-09-30", value: 20000))
    XCTAssertThrowsError(try ledger.applyImport([first,second], replacingMonth: true))
    XCTAssertTrue(ledger.assets.isEmpty); XCTAssertTrue(ledger.valuations.isEmpty)
    var same = second; same.valuation.value = 10000
    let result = try ledger.applyImport([first,same], replacingMonth: true)
    XCTAssertEqual(result.duplicates, 1); XCTAssertEqual(ledger.assets.count, 1)
    XCTAssertEqual(ledger.assets[0].code, "123456"); XCTAssertEqual(ledger.valuations.count, 1)
  }
}
