import Foundation
import XCTest
@testable import LedgerCore

final class NewFinanceTests: XCTestCase {
  private func loan(_ owner: UUID = UUID(), direction: LoanDirection = .borrowed) -> Loan {
    Loan(owner: owner, person: "测试对象", direction: direction, principal: 1_000_001, annualRate: 6,
         months: 12, method: .principal, start: "2026-01-01", firstDue: "2026-02-01")
  }
  func testCreditCardRoundingAndFeesPreserveTotals() throws {
    var l = loan(); l.creditCard = CreditCardInstallment(totalFee: 10_001)
    try l.validate()
    XCTAssertEqual(l.schedule.reduce(0) { $0 + $1.principal }, 1_000_001)
    XCTAssertEqual(l.schedule.reduce(0) { $0 + $1.interest }, 10_001)
    XCTAssertEqual(l.schedule.first?.interest, 833)
    XCTAssertEqual(l.schedule.last?.interest, 838)
    l.creditCard?.feeUpfront = true
    XCTAssertEqual(l.schedule.first?.interest, 10_001)
    XCTAssertTrue(l.schedule.dropFirst().allSatisfy { $0.interest == 0 })
    l.payments = l.schedule.prefix(3).map { Payment(installment: $0.number, date: $0.date, principal: $0.principal, interest: $0.interest) }
    try l.validate()
    XCTAssertEqual(l.remaining(on: "2026-04-01"), 750_002)
    XCTAssertEqual(try JSONDecoder().decode(Loan.self, from: JSONEncoder().encode(l)).creditCard, l.creditCard)
    l.direction = .lent; XCTAssertThrowsError(try l.validate())
  }
  func testSingleSettlementHasOnlyOnePaymentAndActualDayInterest() throws {
    var l = loan(direction: .lent); l.method = .lumpSum; l.principal = 3_650_000; l.annualRate = 10
    try l.validate()
    XCTAssertEqual(l.schedule.count, 1)
    XCTAssertEqual(l.schedule.first?.interest, 31_000)
    XCTAssertEqual(l.remaining(on: "2026-02-01"), l.principal)
    XCTAssertEqual(l.remaining(on: "2026-02-02"), 0)
    l.payments.append(Payment(installment: 2, date: "2026-02-01", principal: 1, interest: 0))
    XCTAssertThrowsError(try l.validate())
    l.payments = []; l.receipts = [LentReceipt(installment: 12, received: false)]
    XCTAssertThrowsError(try l.validate())
  }
  func testOnDemandRemainsOpenOutsideDatedForecastAndStopsAccruingAfterPayment() throws {
    var ledger = Ledger()
    var l = loan(ledger.people[0].id, direction: .lent)
    l.method = .lumpSum; l.onDemand = true; l.principal = 3_650_000; l.annualRate = 10
    l.firstDue = l.start
    try l.validate()
    XCTAssertEqual(l.remaining(on: "2026-03-01"), l.principal)
    XCTAssertFalse(l.isAssumedReceived(l.singleSettlement(on: "2026-01-31"), on: "2026-02-01"))
    l.payments = [Payment(installment: 1, date: "2026-01-11", principal: 1_825_000, interest: 0)]
    XCTAssertEqual(l.singleSettlement(on: "2026-01-21").interest, 15_000)
    ledger.loans = [l]
    let f = ledger.loanForecast(owner: l.owner, direction: .lent, on: "2026-01-21")
    XCTAssertEqual(f.unscheduled.count, 1)
    XCTAssertEqual(f.unscheduled.first?.principal, 1_825_000)
    XCTAssertTrue(f.future.isEmpty); XCTAssertTrue(f.overdue.items.isEmpty)
    l.payments.append(Payment(installment: 1, date: "2026-01-21", principal: 1_825_000, interest: 15_000))
    try l.validate()
    XCTAssertEqual(l.singleSettlement(on: "2026-09-30").interest, 15_000)
    XCTAssertTrue(l.closed)
    XCTAssertEqual(l.remaining(on: "2026-01-05"), l.principal)
    XCTAssertEqual(l.remaining(on: "2026-01-12"), 1_825_000)
  }
  func testEarlyFullSettlementUsesActualDaysAndFreezesInterest() throws {
    var l = loan(direction: .lent)
    l.method = .lumpSum; l.principal = 3_650_000; l.annualRate = 10
    l.payments = [Payment(installment: 1, date: "2026-01-11", principal: 3_650_000, interest: 10_000)]
    try l.validate()
    XCTAssertEqual(l.schedule[0].interest, 10_000)
    XCTAssertTrue(l.closed)
    XCTAssertEqual(l.effectivePayments(on: "2026-01-10").count, 0)
    XCTAssertEqual(l.remaining(on: "2026-01-11"), 0)
    XCTAssertEqual(l.effectivePayments(on: "2026-03-01").reduce(0) { $0 + $1.interest }, 10_000)
  }
  func testCounterpartySummaryIncludesHistoryButSeparatesDirectionAndBook() {
    var ledger = Ledger(); let owner = ledger.people[0].id
    var a = loan(owner, direction: .lent); a.months = 1; a.method = .interestOnly
    var b = loan(owner, direction: .lent); b.firstDue = "2026-12-01"
    let c = loan(owner, direction: .borrowed)
    let d = loan(UUID(), direction: .lent)
    ledger.loans = [a, b, c, d]
    let summary = ledger.counterparties(owner: owner, direction: .lent, on: "2026-03-01")
    XCTAssertEqual(summary.count, 1)
    XCTAssertEqual(summary[0].loans.count, 2)
    XCTAssertEqual(summary[0].principal, 2_000_002)
    XCTAssertEqual(summary[0].remaining, 1_000_001)
    XCTAssertEqual(summary[0].interest, 5_000)
    XCTAssertEqual(ledger.counterparties(owner: owner, direction: .borrowed, on: "2026-03-01")[0].interest, 5_000)
  }
  func testSmallFundFilterMergesPlatformsKeepsBoundaryAndUnknownWithoutChangingTotals() {
    var ledger = Ledger(); let owner = ledger.people[0].id
    let values: [(String, String, Int64?)] = [("合并A", "支付宝", 120_000), ("合并A", "京东金融", 90_000), ("小额", "招行", 199_999), ("边界", "招行", 200_000), ("未知", "招行", nil)]
    for (name, platform, value) in values {
      let a = Asset(owner: owner, account: platform, name: name, kind: .fund)
      ledger.assets.append(a)
      if let value { ledger.put(Valuation(asset: a.id, date: "2026-09-30", value: value)) }
    }
    let total = ledger.totals(owner: owner, on: "2026-09-30").funds
    let shown = ledger.visibleFundIDs(owner: owner, minimum: 200_000, on: "2026-09-30")
    XCTAssertEqual(shown.count, 4)
    XCTAssertFalse(shown.contains(ledger.assets[2].id))
    XCTAssertTrue(shown.contains(ledger.assets[3].id))
    XCTAssertEqual(ledger.totals(owner: owner, on: "2026-09-30").funds, total)
    XCTAssertTrue(ledger.visibleFundIDs(owner: UUID(), minimum: 200_000).isEmpty)
  }
  func testHoldingSortKeepsUnknownLastAndSupportsNegativeReturns() {
    let amounts: [(String, Int64?)] = [("未知", nil), ("亏损", -100), ("盈利", 250), ("零", 0), ("相同B", 250), ("相同A", 250)]
    let descending = amounts.sorted { HoldingSort.precedes($0.1, $1.1, descending: true, leftName: $0.0, rightName: $1.0) }
    let ascending = amounts.sorted { HoldingSort.precedes($0.1, $1.1, descending: false, leftName: $0.0, rightName: $1.0) }
    XCTAssertEqual(descending.map { $0.1 }, [250, 250, 250, 0, -100, nil])
    XCTAssertEqual(ascending.map { $0.1 }, [-100, 0, 250, 250, 250, nil])
    XCTAssertTrue(descending.firstIndex { $0.0 == "相同A" }! < descending.firstIndex { $0.0 == "相同B" }!)
    XCTAssertEqual(HoldingSort.cost.amount(value: 50, cost: 40, gain: 10), 40)
    XCTAssertEqual(HoldingSort.gain.amount(value: 50, cost: 40, gain: 10), 10)
  }
  func testClassificationBackupRoundTripAndLegacyCompatibility() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let database = try Database(url: root.appendingPathComponent("ledger.sqlite"))
    let ledger = Ledger(); try database.save(ledger)
    let preferences = Data(#"{"online":false,"keywords":{"纳斯达克":"纳指,纳斯达克"}}"#.utf8)
    try preferences.write(to: root.appendingPathComponent("Classification.json"))
    var captured = try LedgerBackup.capture(ledger, folder: root)
    XCTAssertEqual(captured.classificationSettings, preferences)
    let other = Data(#"{"online":true,"keywords":{}}"#.utf8)
    try other.write(to: root.appendingPathComponent("Classification.json"))
    let safety = try captured.restore(to: database, current: ledger, folder: root)
    XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("Classification.json")), preferences)
    XCTAssertEqual(try LedgerBackup.read(from: safety).classificationSettings, other)
    let legacy = LedgerBackup(ledger: ledger, images: [:])
    _ = try legacy.restore(to: database, current: ledger, folder: root)
    XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("Classification.json")), preferences)
    captured.classificationSettings = Data(#"{"online":"bad","keywords":{}}"#.utf8)
    XCTAssertThrowsError(try captured.restore(to: database, current: ledger, folder: root))
    XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("Classification.json")), preferences)
  }
}
