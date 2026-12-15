import XCTest
@testable import LedgerCore

final class PensionTests: XCTestCase {
  func testContributionsAreSeparateFromHoldingsAndCountedOnce() throws {
    var ledger = Ledger()
    let account = Asset(owner: ledger.people[0].id, account: "银行", name: "养老金", kind: .pension)
    ledger.assets = [account]
    ledger.put(Valuation(asset: account.id, date: "2026-08-31", value: 6_000_000))
    let snapshot = PensionSnapshot(asset: account.id, date: "2026-09-30", total: 6_982_821, gain: 982_796, cash: 0,
      holdings: [PensionHolding(name: "测试Y", value: 6_982_821, gain: 982_796)])
    ledger.putPension(snapshot)
    ledger.pensionMovements = [PensionMovement(asset: account.id, date: "2026-09-01", kind: .deposit, amount: 600_000)]
    try ledger.validate()
    XCTAssertEqual(ledger.totals(on: "2026-09-30").assets, 6_982_821)
    XCTAssertEqual(ledger.totals(on: "2026-09-30").funds, 0)
    XCTAssertEqual(ledger.pensionDeposits(owner: account.owner, year: "2026"), 600_000)
    XCTAssertNil(ledger.pensionProfit(asset: account.id, month: "2026-09"))
    ledger.confirmations = [MonthConfirmation(asset: account.id, month: "2026-09")]
    XCTAssertEqual(ledger.pensionProfit(asset: account.id, month: "2026-09"), 382_821)
    XCTAssertEqual(ledger.month("2026-09", kind: .pension).cost, 6_000_025)
    XCTAssertEqual(ledger.month("2026-09", kind: .pension).profit, 382_821)
    ledger.pensionMovements?.append(PensionMovement(asset: account.id, date: "2026-10-01", kind: .deposit, amount: 600_001))
    XCTAssertThrowsError(try ledger.validate())
    ledger.pensionMovements?.removeLast()
    ledger.pensionMovements?.append(PensionMovement(asset: account.id, date: "2025-10-01", kind: .deposit, amount: 1_200_000))
    try ledger.validate()
    let restored = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger))
    XCTAssertEqual(restored.pensionSnapshots?.first?.total, 6_982_821)
  }
  func testLegacyLedgerAndYRecognition() throws {
    var data = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Ledger())) as! [String: Any]
    data.removeValue(forKey: "pensionSnapshots")
    data.removeValue(forKey: "pensionMovements")
    let legacy = try JSONDecoder().decode(Ledger.self, from: JSONSerialization.data(withJSONObject: data))
    try legacy.validate()
    XCTAssertNil(legacy.pensionSnapshots)
    XCTAssertTrue(ScreenshotParser.isPensionName("测试沪深300ETF联接Y"))
    XCTAssertTrue(ScreenshotParser.isPensionName("养老目标 (FOF) Y"))
    XCTAssertFalse(ScreenshotParser.isPensionName("测试沪深300ETF联接A"))
    XCTAssertFalse(ScreenshotParser.isPensionName("Y 科技精选A"))
  }
}

extension PensionTests {
  func testOverlappingPensionPagesMergeWithoutDoubleCounting() throws {
    let asset = UUID()
    let a = PensionHolding(name: "基金A Y", value: 10000, gain: 1000)
    let b = PensionHolding(name: "基金B Y", value: 20000, gain: 2000)
    let first = PensionSnapshot(asset: asset, date: "2026-09-30", total: 30000, gain: 3000, cash: 0, holdings: [a])
    let second = PensionSnapshot(asset: asset, date: "2026-09-30", total: 30000, gain: 3000, cash: 0, holdings: [a,b])
    let merged = try first.merging(second)
    XCTAssertEqual(merged.holdings.count, 2)
    XCTAssertTrue(merged.complete)
    var conflict = second
    conflict.total = 40000
    XCTAssertThrowsError(try first.merging(conflict))
  }
}

extension PensionTests {
  func testHoldingHistoryNeedsNoDepositsAndUsesLatestMonthlyRecord() {
    var ledger = Ledger()
    let owner = ledger.people[0].id
    let account = Asset(owner: owner, account: "银行", name: "养老金", kind: .pension)
    let other = Asset(owner: UUID(), account: "银行", name: "其他账本", kind: .pension)
    ledger.assets = [account, other]
    ledger.put(Valuation(asset: account.id, date: "2026-07-20", value: 120000, gain: 20000))
    ledger.put(Valuation(asset: account.id, date: "2026-08-01", value: 118000, gain: 18000))
    ledger.put(Valuation(asset: account.id, date: "2026-08-31", value: 130000, cost: 80000, gain: 30000))
    ledger.put(Valuation(asset: account.id, date: "2026-09-30", value: 140000))
    ledger.put(Valuation(asset: other.id, date: "2026-08-31", value: 990000, gain: 2000))
    ledger.put(Valuation(asset: account.id, date: "2026-10-31", value: 150000, gain: 50000))
    let history = ledger.pensionHistory(owner: owner, on: "2026-09-30")
    XCTAssertEqual(history.map(\.month), ["2026-07", "2026-08", "2026-09"])
    XCTAssertEqual(history.map(\.value), [120000, 130000, 140000])
    XCTAssertEqual(history[1].cost, 100000)
    XCTAssertEqual(history[1].gain, 30000)
    XCTAssertEqual(history[1].oldestDate, "2026-08-31")
    XCTAssertNil(history[2].cost)
    XCTAssertNil(history[2].gain)
    XCTAssertEqual(ledger.month("2026-08", owner: owner, kind: .pension).cost, 100000)
    XCTAssertEqual(ledger.pensionDeposits(owner: owner, year: "2026"), 0)
  }
}

extension PensionTests {
  func testPensionAccountSelectionUsesSameScopeForAmountPrincipalAndGain() {
    var ledger = Ledger()
    let owner = ledger.people[0].id
    let first = Asset(owner: owner, account: "招行", name: "养老金", kind: .pension)
    let second = Asset(owner: owner, account: "另一账户", name: "养老金", kind: .pension)
    let outsider = Asset(owner: UUID(), account: "招行", name: "另一账本", kind: .pension)
    ledger.assets = [first, second, outsider]
    ledger.put(Valuation(asset: first.id, date: "2026-08-31", value: 120000, gain: 20000))
    ledger.put(Valuation(asset: first.id, date: "2026-09-30", value: 125000, gain: 25000))
    ledger.put(Valuation(asset: second.id, date: "2026-09-20", value: 90000, gain: -10000))
    ledger.put(Valuation(asset: outsider.id, date: "2026-09-30", value: 999999, gain: 1))
    let all = ledger.pensionHistory(owner: owner, on: "2026-09-30").last!
    XCTAssertEqual(all.value, 215000)
    XCTAssertEqual(all.cost, 200000)
    XCTAssertEqual(all.gain, 15000)
    let selected = ledger.pensionHistory(owner: owner, asset: second.id, on: "2026-09-30")
    XCTAssertEqual(selected.count, 1)
    XCTAssertEqual(selected[0].value, 90000)
    XCTAssertEqual(selected[0].cost, 100000)
    XCTAssertEqual(selected[0].gain, -10000)
    XCTAssertTrue(ledger.pensionHistory(owner: owner, asset: outsider.id).isEmpty)
  }
}
