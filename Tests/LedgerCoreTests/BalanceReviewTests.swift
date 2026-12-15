import XCTest
@testable import LedgerCore

final class BalanceReviewTests: XCTestCase {
  private var ledger = Ledger()

  private func add(_ name: String, _ kind: AssetKind = .fund, book: Int = 0) -> Asset {
    let asset = Asset(owner: ledger.people[book].id, account: "账户", name: name, kind: kind)
    ledger.assets.append(asset)
    return asset
  }

  private func record(_ asset: Asset, _ amount: Int64, _ date: String = "2024-02-29") {
    ledger.put(Valuation(asset: asset.id, date: date, value: amount))
  }

  func testPartialCategoryShowsOmissionsButExplicitZeroResolvesThem() {
    let a = add("甲"), b = add("乙"), c = add("丙")
    record(a, 10); record(b, 20); record(c, 0)
    record(a, 14, "2024-03-02"); record(b, 0, "2024-03-21")
    let review = ledger.balanceReview(on: "2024-03-20")
    XCTAssertEqual(review.previousDate, "2024-02-29")
    XCTAssertEqual(review.pendingCount, 1)
    XCTAssertEqual(review.lines.first?.asset.id, b.id)
    XCTAssertEqual(review.lines.first?.status, .missing)
    XCTAssertNil(review.lines.first?.current)
    XCTAssertEqual(review.lines.count, 2)
    XCTAssertEqual(review.netChange, -16)
    let updated = ledger.balanceReview(on: "2024-03-21")
    XCTAssertEqual(updated.pendingCount, 0)
    XCTAssertEqual(updated.lines.first { $0.asset.id == b.id }?.status, .cleared)
    XCTAssertEqual(updated.netChange, -16)
  }

  func testEachBookCarriesItsOwnWholeGroupWithoutEditingAnything() {
    ledger.people.append(Person(name: "家庭成员"))
    let a = add("甲"), b = add("乙", book: 1), c = add("现金", .cash)
    record(a, 111); record(b, 222); record(c, 333, "2023-12-31")
    record(a, 100, "2024-03-05")
    let before = ledger.valuations
    let all = ledger.balanceReview(on: "2024-03-17")
    XCTAssertEqual(all.pendingCount, 2)
    XCTAssertEqual(all.lines.filter { $0.status == .carried }.count, 2)
    XCTAssertEqual(all.lines.first { $0.id == c.id }?.current?.date, "2023-12-31")
    XCTAssertEqual(all.current.net, 655)
    XCTAssertEqual(all.netChange, -11)
    let mine = ledger.balanceReview(owner: a.owner, on: "2024-03-17")
    XCTAssertEqual(mine.pendingCount, 1)
    XCTAssertEqual(mine.current.net, 433)
    XCTAssertNil(ledger.valuation(c.id, in: "2024-03"))
    XCTAssertEqual(ledger.valuations, before)
  }

  func testDebtDoesNotCarryAndContributesWithOppositeSign() {
    let cash = add("存款", .cash), debt = add("信用卡", .debt)
    record(cash, 10_000); record(debt, 7_000)
    record(cash, 12_000, "2024-03-02")
    let review = ledger.balanceReview(on: "2024-03-15")
    XCTAssertEqual(review.current.debt, 0)
    XCTAssertEqual(review.lines.first?.status, .missing)
    XCTAssertEqual(review.changes.last?.impact, 7_000)
    XCTAssertEqual(review.netChange, 9_000)
    XCTAssertEqual(review.changes.reduce(0) { $0 + $1.impact }, 9_000)
  }

  func testNoBaselineAndActivityWithoutValuation() {
    let fund = add("甲")
    ledger.flows = [.init(asset: fund.id, date: "2024-01-15", kind: .buy, amount: 123)]
    let empty = ledger.balanceReview(on: "2024-01-14")
    XCTAssertTrue(empty.lines.isEmpty)
    let pending = ledger.balanceReview(on: "2024-01-16")
    XCTAssertEqual(pending.lines.first?.status, .activity)
    XCTAssertNil(pending.netChange)
    record(fund, 120, "2024-01-16")
    let updated = ledger.balanceReview(on: "2024-01-17")
    XCTAssertEqual(updated.pendingCount, 0)
    XCTAssertNil(updated.netChange)
    XCTAssertEqual(updated.lines.first?.status, .new)
    ledger.flows.append(.init(asset: fund.id, date: "2024-02-01", kind: .sell, amount: 120))
    let carried = ledger.balanceReview(on: "2024-02-01")
    XCTAssertEqual(carried.lines.first?.status, .activity)
    XCTAssertEqual(carried.lines.first?.current?.value, 120)
  }

  func testCashSuggestionsIgnoreOtherBooksRecordedAndZeroBalances() {
    ledger.people.append(Person(name: "另一账本"))
    let a = add("现金", .cash), b = add("银行", .cash), c = add("旧卡", .cash), d = add("其他", .cash, book: 1)
    record(a, 100); record(b, 200); record(c, 0); record(d, 400)
    record(a, 111, "2024-03-02")
    let rows = ledger.previousCashAccounts(owner: a.owner, on: "2024-03-20")
    XCTAssertEqual(rows.map(\.id), [b.id])
    XCTAssertEqual(rows.first?.previous?.value, 200)
    XCTAssertNil(ledger.valuation(b.id, in: "2024-03"))
  }
}
