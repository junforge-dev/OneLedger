import XCTest
@testable import LedgerCore

final class MonthlyAssetTests: XCTestCase {
  func testReportedBalancesCarryOnlyTheLatestMonthPerAssetKindAndBook() {
    var ledger = Ledger()
    let owner = ledger.people[0].id
    let other = Person(name: "其他账本"); ledger.people.append(other)
    for (index, kind) in AssetKind.allCases.enumerated() {
      let asset = Asset(owner: owner, account: "银行", name: kind.rawValue, kind: kind)
      ledger.assets.append(asset)
      ledger.put(Valuation(asset: asset.id, date: "2026-08-31", value: Int64(index + 1) * 10000))
      if kind == .fund || kind == .cash {
        ledger.put(Valuation(asset: asset.id, date: "2026-09-15", value: 20000))
        ledger.put(Valuation(asset: asset.id, date: "2026-09-30", value: 30000))
      } else if kind == .pension {
        ledger.put(Valuation(asset: asset.id, date: "2026-09-30", value: 0))
      }
      ledger.put(Valuation(asset: asset.id, date: "2026-10-01", value: 90000))
    }
    let outsider = Asset(owner: other.id, account: "银行", name: "基金", kind: .fund)
    ledger.assets.append(outsider)
    ledger.put(Valuation(asset: outsider.id, date: "2026-09-30", value: 70000))
    let september = ledger.totals(owner: owner, on: "2026-09-30")
    XCTAssertEqual(september.funds, 30000)
    XCTAssertEqual(september.cash, 30000)
    XCTAssertEqual(september.pension, 0)
    XCTAssertEqual(september.other, 90000)
    XCTAssertEqual(september.debt, 0)
    XCTAssertEqual(september.assets, 150000)
    XCTAssertEqual(ledger.totals(on: "2026-09-30").assets, 220000)
    XCTAssertEqual(ledger.totals(owner: owner, on: "2026-09-20").assets, 160000)
    XCTAssertNil(ledger.valuation(ledger.assets[0].id, in: "2026-07"))
    XCTAssertNil(ledger.valuation(ledger.assets[0].id, in: "2026-11", on: "2026-11-30"))
    XCTAssertEqual(ledger.totals(owner: owner, on: "2026-11-30").assets, 450000)
    let pension = ledger.assets.first { $0.kind == .pension }!
    XCTAssertEqual(ledger.valuation(pension.id, in: "2026-09", on: "2026-09-30")?.value, 0)
  }
  func testUnrecordedMonthDoesNotEraseHistoricalDataOrChangeLoanBalances() {
    var ledger = Ledger(); let owner = ledger.people[0].id
    let fund = Asset(owner: owner, account: "平台", name: "基金", kind: .fund)
    ledger.assets = [fund]
    ledger.put(Valuation(asset: fund.id, date: "2026-08-31", value: 50000, gain: 5000))
    ledger.loans = [Loan(owner: owner, person: "借款", direction: .borrowed, principal: 10000,
      annualRate: 0, months: 12, method: .interestOnly, start: "2026-08-01", firstDue: "2026-09-01")]
    XCTAssertEqual(ledger.totals(owner: owner, on: "2026-09-30").funds, 50000)
    XCTAssertEqual(ledger.totals(owner: owner, on: "2026-09-30").debt, 10000)
    XCTAssertEqual(ledger.totals(owner: owner, on: "2026-08-31").funds, 50000)
    XCTAssertEqual(ledger.valuations.count, 1)
    XCTAssertEqual(ledger.month("2026-09", owner: owner).value, 0)
    XCTAssertNil(ledger.month("2026-09", owner: owner).holdingGain)
    XCTAssertNil(ledger.month("2026-09", owner: owner).profit)
  }
  func testPartiallyUpdatedMonthDoesNotCarryForwardFundsOrPensionAccounts() {
    var ledger = Ledger(); let owner = ledger.people[0].id
    let first = Asset(owner: owner, account: "A", name: "基金", kind: .fund)
    let second = Asset(owner: owner, account: "B", name: "基金", kind: .fund)
    let pensionA = Asset(owner: owner, account: "A", name: "养老金", kind: .pension)
    let pensionB = Asset(owner: owner, account: "B", name: "养老金", kind: .pension)
    ledger.assets = [first, second, pensionA, pensionB]
    for asset in ledger.assets {
      ledger.put(Valuation(asset: asset.id, date: "2026-08-31", value: 10000, gain: 1000))
    }
    ledger.put(Valuation(asset: first.id, date: "2026-09-30", value: 20000, gain: 2000))
    ledger.put(Valuation(asset: pensionB.id, date: "2026-09-30", value: 30000, gain: 3000))
    XCTAssertEqual(ledger.totals(owner: owner, on: "2026-11-30").funds, 20000)
    XCTAssertEqual(ledger.totals(owner: owner, on: "2026-11-30").pension, 30000)
    let funds = ledger.month("2026-09", owner: owner)
    XCTAssertEqual(funds.value, 20000)
    XCTAssertEqual(funds.cost, 18000)
    XCTAssertEqual(funds.holdingGain, 2000)
    XCTAssertNil(funds.profit)
    let pensions = ledger.pensionMonth("2026-09", owner: owner)
    XCTAssertEqual(pensions.value, 30000)
    XCTAssertEqual(pensions.cost, 27000)
    XCTAssertEqual(pensions.holdingGain, 3000)
    XCTAssertNil(pensions.profit)
    XCTAssertGreaterThan(funds.missing, 0)
    XCTAssertGreaterThan(pensions.missing, 0)
    let history = ledger.pensionHistory(owner: owner, on: "2026-09-30")
    XCTAssertEqual(history.map(\.value), [20000, 30000])
    XCTAssertEqual(history.last?.oldestDate, "2026-09-30")
    // Previous-month platform holdings cannot make a small current-month holding pass the filter.
    XCTAssertFalse(ledger.visibleFundIDs(owner: owner, minimum: 25000, on: "2026-09-30").contains(first.id))
  }
}
