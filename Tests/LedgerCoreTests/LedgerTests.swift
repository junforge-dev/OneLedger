import XCTest

@testable import LedgerCore

final class LedgerTests: XCTestCase {
  func testHoldingPrincipalDerivesFromGainAndPreservesManualCorrection() {
    var value = Valuation(asset: UUID(), date: "2026-09-30", value: 1780182, gain: -15918)
    XCTAssertEqual(value.holdingCost, 1796100)
    value.gain = 280182
    XCTAssertEqual(value.holdingCost, 1500000)
    value.cost = 1400000
    XCTAssertEqual(value.holdingCost, 1400000)
    XCTAssertNil(Money.holdingPrincipal(value: 100, gain: nil))
    XCTAssertNil(Money.holdingPrincipal(value: 100, gain: 101))
    XCTAssertNil(Money.holdingPrincipal(value: Int64.max, gain: -1))
    XCTAssertEqual(Money.holdingPrincipal(value: 100, gain: 0), 100)
  }
  func testMonthlyCostUsesDerivedPrincipalWithoutTreatingItAsPensionDeposits() {
    var ledger = Ledger()
    let fund = Asset(owner: ledger.people[0].id, account: "支付宝", name: "基金", kind: .fund, category: "科技")
    ledger.assets = [fund]
    ledger.put(Valuation(asset: fund.id, date: "2026-08-31", value: 12000, gain: 2000))
    XCTAssertEqual(ledger.month("2026-08", category: "科技").cost, 10000)
    let pension = PensionHolding(name: "养老金基金Y", value: 1611283, gain: 411258)
    XCTAssertEqual(pension.holdingCost, 1200025)
    XCTAssertEqual(ledger.pensionDeposits(owner: ledger.people[0].id, year: "2026"), 0)
  }
  func testFlowsWithoutValuationKeepMonthlyResultIncomplete() throws {
    var l = Ledger()
    let priced = Asset(owner: l.people[0].id, account: "甲", name: "已估值基金", kind: .fund)
    let missing = Asset(owner: l.people[0].id, account: "乙", name: "待估值基金", kind: .fund)
    l.assets = [priced, missing]
    l.put(Valuation(asset: priced.id, date: "2026-07-31", value: 10000, cost: 9000, gain: 1000))
    l.put(Valuation(asset: priced.id, date: "2026-08-31", value: 12000, cost: 9000, gain: 3000))
    l.flows = [InvestmentFlow(asset: missing.id, date: "2026-08-10", kind: .buy, amount: 50000)]
    l.confirmations = [MonthConfirmation(asset: priced.id, month: "2026-08")]
    let result = l.month("2026-08")
    XCTAssertEqual(result.netIn, 50000)
    XCTAssertEqual(result.missing, 1)
    XCTAssertNil(result.profit)
    XCTAssertEqual(result.cost, 9000)
    XCTAssertEqual(result.holdingGain, 3000)
    XCTAssertEqual(result.value, 12000)
    try l.validate()
  }
  func testClearingPendingRestoresMonthlyCoverage() throws {
    var l = Ledger()
    let a = Asset(owner: l.people[0].id, account: "甲", name: "基金", kind: .fund)
    l.assets = [a]
    l.put(Valuation(asset: a.id, date: "2026-07-31", value: 10000))
    l.put(Valuation(asset: a.id, date: "2026-08-31", value: 12000, pending: 500))
    l.confirmations = [MonthConfirmation(asset: a.id, month: "2026-08")]
    XCTAssertNil(l.month("2026-08").profit)
    l.put(Valuation(asset: a.id, date: "2026-08-31", value: 12000, pending: 0))
    XCTAssertEqual(l.month("2026-08").profit, 2000)
  }
  func testDecimalAnnuityAndVerySmallRate() throws {
    let normal = loan(.annuity, rate: 6, amount: 12_000_000)
    XCTAssertEqual(normal.schedule[0].total, 1_032_797)
    XCTAssertEqual(normal.schedule[0].interest, 60000)
    let tiny = loan(.annuity, rate: Decimal(string: "0.000001")!)
    try tiny.validate()
    XCTAssertEqual(tiny.schedule[0].total, 833333)
    XCTAssertEqual(tiny.schedule.reduce(0) { $0 + $1.principal }, tiny.principal)
    var invalid = tiny
    invalid.annualRate = Decimal(string: "0.0000000000001")!
    XCTAssertThrowsError(try invalid.validate())
  }
  func testMoneyStrictDecimal() {
    XCTAssertEqual(Money.parse("1,234.56"), 123456)
    XCTAssertEqual(Money.parse("-0.01"), -1)
    XCTAssertNil(Money.parse("12abc"))
    XCTAssertNil(Money.parse("0.001"))
    XCTAssertEqual(ScreenshotParser.number("81.836.07"), 8_183_607)
  }
  func testImportOverlappingRowsAndAtomicConflict() throws {
    var l = Ledger()
    let a = Asset(owner: l.people[0].id, account: "平台甲", name: "同名基金A", kind: .fund)
    let b = Asset(owner: l.people[0].id, account: "平台乙", name: "同名基金A", kind: .fund)
    let ra = ImportRecord(
      asset: a, valuation: Valuation(asset: a.id, date: "2026-08-31", value: 100))
    let rb = ImportRecord(
      asset: b, valuation: Valuation(asset: b.id, date: "2026-08-31", value: 200))
    let r = try l.applyImport([ra, ra, rb])
    XCTAssertEqual(r.added, 2)
    XCTAssertEqual(r.duplicates, 1)
    XCTAssertEqual(l.totals(on: "2026-08-31").assets, 300)
    var conflict = ra
    conflict.valuation.value = 999
    XCTAssertThrowsError(try l.applyImport([rb, conflict]))
    XCTAssertEqual(l.totals(on: "2026-08-31").assets, 300)
  }
  func loan(_ method: RepaymentMethod, rate: Decimal = 6, amount: Int64 = 10_000_001) -> Loan {
    Loan(
      owner: UUID(), person: "测试", direction: .lent, principal: amount, annualRate: rate,
      months: 12, method: method, start: "2026-01-31", firstDue: "2026-02-28")
  }
  func testPrincipalConservationAndZeroInterest() throws {
    for method in RepaymentMethod.allCases {
      for rate in [Decimal(0), Decimal(6), Decimal(100)] {
        let l = loan(method, rate: rate)
        try l.validate()
        XCTAssertEqual(l.schedule.reduce(0, { $0 + $1.principal }), l.principal)
        XCTAssertTrue(l.schedule.allSatisfy { $0.principal >= 0 })
        if rate == 0 { XCTAssertEqual(l.schedule.reduce(0, { $0 + $1.interest }), 0) }
      }
    }
  }
  func testMonthEndAndLeapYear() {
    XCTAssertEqual(Day.addMonths("2024-01-31", 1), "2024-02-29")
    XCTAssertEqual(Day.addMonths("2024-01-31", 2), "2024-03-31")
    XCTAssertEqual(Day.monthEnd("2026-02"), "2026-02-28")
    XCTAssertNil(Day.date("2026-02-30"))
  }
  func testPartialPaymentAndOverpayment() throws {
    var l = loan(.principal)
    let row = l.schedule[0]
    l.payments.append(Payment(installment: 1, date: "2026-02-28", principal: 100, interest: 0))
    try l.validate()
    XCTAssertEqual(l.remaining(on: "2026-02-27"), l.principal)
    XCTAssertEqual(l.remaining(on: "2026-03-01"), l.principal - 100)
    XCTAssertEqual(l.next?.number, 1)
    l.payments.append(
      Payment(installment: 1, date: "2026-02-28", principal: row.principal, interest: row.interest))
    XCTAssertThrowsError(try l.validate())
  }
  func testCashFlowsVersusHoldingGain() throws {
    var l = Ledger()
    let a = Asset(owner: l.people[0].id, account: "测试", name: "基金", kind: .fund)
    l.assets = [a]
    l.put(Valuation(asset: a.id, date: "2026-07-31", value: 100000, cost: 90000, gain: 10000))
    l.put(Valuation(asset: a.id, date: "2026-08-31", value: 85000, cost: 80000, gain: 5000))
    l.flows = [
      InvestmentFlow(asset: a.id, date: "2026-08-10", kind: .sell, amount: 20000),
      InvestmentFlow(asset: a.id, date: "2026-08-15", kind: .dividend, amount: 1000),
    ]
    XCTAssertNil(l.month("2026-08").profit)
    l.confirmations = [MonthConfirmation(asset: a.id, month: "2026-08")]
    XCTAssertEqual(l.month("2026-08").profit, 6000)
    XCTAssertEqual(l.month("2026-08").holdingGain, 5000)
    l.valuations[1].pending = 100
    XCTAssertNil(l.month("2026-08").profit)
    try l.validate()
  }
  func testPensionCountedOnceAndOwnerIsolation() throws {
    var l = Ledger()
    let wife = Person(name: "太太")
    l.people.append(wife)
    let a = Asset(owner: l.people[0].id, account: "银行", name: "养老金", kind: .pension)
    let b = Asset(owner: wife.id, account: "银行", name: "基金", kind: .fund)
    l.assets = [a, b]
    l.put(Valuation(asset: a.id, date: "2026-08-31", value: 7_024_762))
    l.put(Valuation(asset: b.id, date: "2026-08-31", value: 100000))
    XCTAssertEqual(l.totals(on: "2026-08-31").assets, 7_124_762)
    XCTAssertEqual(l.totals(on: "2026-08-31").funds, 100000)
    XCTAssertEqual(l.totals(owner: wife.id, on: "2026-08-31").assets, 100000)
    XCTAssertNil(l.month("2026-08", kind: .pension).cost)
    try l.validate()
  }
  func testSQLiteRoundTripAndFailedSaveDoesNotLoseData() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try Database(url: dir.appendingPathComponent("ledger.sqlite"))
    var l = Ledger()
    l.people.append(Person(name: "太太"))
    try db.save(l)
    XCTAssertEqual(try db.load().people.count, 2)
    l.people = []
    XCTAssertThrowsError(try db.save(l))
    XCTAssertEqual(try db.load().people.count, 2)
  }
  func testSameDaySnapshotReplacementKeepsHistory() throws {
    var l = Ledger()
    let a = Asset(owner: l.people[0].id, account: "甲", name: "基金A", kind: .fund)
    l.assets = [a]
    l.put(Valuation(asset: a.id, date: "2026-07-31", value: 100))
    l.put(Valuation(asset: a.id, date: "2026-08-31", value: 200))
    l.put(Valuation(asset: a.id, date: "2026-08-31", value: 300))
    XCTAssertEqual(l.valuations.count, 2)
    XCTAssertEqual(l.latest(a.id, on: "2026-07-31")?.value, 100)
    XCTAssertEqual(l.latest(a.id)?.value, 300)
    try l.validate()
  }
}
