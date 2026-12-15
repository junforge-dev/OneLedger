import XCTest
@testable import LedgerCore

final class MonthlyValuationIndexTests: XCTestCase {
  func testIndexPreservesMonthIsolationLatestRecordAndMergedFundFilter() {
    var ledger = Ledger()
    let owner = ledger.people[0].id, other = UUID()
    let first = Asset(owner: owner, account: "账户1", name: "同一基金", kind: .fund)
    let second = Asset(owner: owner, account: "账户2", name: "同一基金", kind: .fund)
    let foreign = Asset(owner: other, account: "账户3", name: "同一基金", kind: .fund)
    ledger.assets = [first, second, foreign]
    ledger.valuations = [
      Valuation(asset: first.id, date: "2026-09-30", value: 90000),
      Valuation(asset: first.id, date: "2026-10-01", value: 11000, gain: 1000),
      Valuation(asset: first.id, date: "2026-10-02", value: 12000, gain: 2000),
      Valuation(asset: first.id, date: "2026-10-10", value: 70000),
      Valuation(asset: second.id, date: "2026-10-01", value: 13000),
      Valuation(asset: foreign.id, date: "2026-10-01", value: 50000),
    ]
    let index = MonthlyValuationIndex(valuations: ledger.valuations, month: "2026-10", on: "2026-10-03")
    for asset in ledger.assets {
      XCTAssertEqual(index.values[asset.id], ledger.valuation(asset.id, in: "2026-10", on: "2026-10-03"))
    }
    let grouped = index.holdingSummaries([first, second])
    XCTAssertEqual(grouped.count, 1)
    XCTAssertEqual(grouped.first?.value, 25000)
    XCTAssertNil(grouped.first?.cost)
    XCTAssertNil(grouped.first?.gain)
    XCTAssertEqual(index.visibleFundIDs(ledger.assets, owner: owner, minimum: 20000), [first.id, second.id])
    XCTAssertEqual(index.visibleFundIDs(ledger.assets, owner: owner, minimum: 30000), [])
    let missing = MonthlyValuationIndex(valuations: ledger.valuations, month: "2026-11", on: "2026-11-30")
    XCTAssertTrue(missing.values.isEmpty)
    XCTAssertTrue(missing.holdingSummaries(ledger.assets).isEmpty)
  }
}
