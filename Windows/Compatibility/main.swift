// Compile alongside Sources/LedgerCore/*.swift on macOS. Contains synthetic data only.
import Foundation

struct ExpectedLoan: Codable { var id: UUID; var on: String; var schedule: [Installment]; var remaining: Int64; var balancePrincipal: Int64; var balanceInterest: Int64; var paidPrincipal: Int64; var paidInterest: Int64; var unpaidDueInterest: Int64; var pending: [ExpectedPending] }
struct ExpectedPending: Codable { var number: Int; var date: String; var principal: Int64; var interest: Int64; var unscheduled: Bool }
struct ExpectedTotals: Codable { var on: String; var owner: UUID?; var assets: Int64; var debt: Int64; var net: Int64 }
struct ExpectedMonth: Codable { var month: String; var owner: UUID; var value: Int64; var cost: Int64?; var holdingGain: Int64?; var netIn: Int64; var profit: Int64?; var missing: Int }
struct Expectations: Codable { var loans: [ExpectedLoan]; var totals: [ExpectedTotals]; var months: [ExpectedMonth] }

private func createFixture(in directory: URL) throws -> Ledger {
  var ledger = Ledger()
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  ledger.people = [Person(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: "测试账本"), Person(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, name: "家人")]
  let owner = ledger.people[0].id
  let image = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jD1sAAAAASUVORK5CYII=")!
  let hash = LedgerBackup.hash(image)
  ledger.sources = [ImportSource(id: hash, file: hash + ".png", rawText: "Synthetic cross-platform fixture")]
  ledger.sources[0].importedAt = "2026-08-31"
  let fund = Asset(owner: owner, account: "测试平台", name: "测试基金 A", code: "000001", kind: .fund, category: "科技")
  let pension = Asset(owner: owner, account: "测试银行", name: "个人养老金", kind: .pension, category: "个人养老金")
  let cash = Asset(owner: ledger.people[1].id, account: "银行", name: "存款", kind: .cash)
  ledger.assets = [fund, pension, cash]
  ledger.put(Valuation(asset: fund.id, date: "2026-07-31", value: 100000, cost: 90000, gain: 10000))
  var value = Valuation(asset: fund.id, date: "2026-08-31", value: 120500, cost: 100000, gain: 20500, source: hash)
  value.screenshotHoldings = [ScreenshotHolding(value, source: hash)]
  ledger.put(value)
  ledger.put(Valuation(asset: cash.id, date: "2026-08-31", value: 330000))
  ledger.putPension(PensionSnapshot(asset: pension.id, date: "2026-08-31", total: 250000, gain: nil, cash: 100000, holdings: [PensionHolding(name: "养老产品", value: 150000, gain: nil)], source: hash))
  ledger.flows = [InvestmentFlow(asset: fund.id, date: "2026-08-02", kind: .buy, amount: 10000), InvestmentFlow(asset: fund.id, date: "2026-08-03", kind: .dividend, amount: 300)]
  ledger.confirmations = [MonthConfirmation(asset: fund.id, month: "2026-08")]
  ledger.pensionMovements = [PensionMovement(asset: pension.id, date: "2026-08-01", kind: .deposit, amount: 200000)]
  ledger.assetScreenshots = [AssetScreenshot(owner: owner, date: "2026-08-31", source: hash, account: "测试平台", note: "跨平台样本")]
  for method in RepaymentMethod.allCases {
    for rate in [Decimal(0), Decimal(string: "5.125")!, Decimal(100)] {
      var loan = Loan(owner: owner, person: method.rawValue + "-" + rate.description, direction: .borrowed, principal: 1000001, annualRate: rate, months: 12, method: method, start: "2026-01-01", firstDue: "2026-02-01")
      loan.attachmentSources = [hash]
      ledger.loans.append(loan)
    }
  }
  var lent = Loan(owner: owner, person: "分期借出", direction: .lent, principal: 120000, annualRate: 12, months: 12, method: .principal, start: "2026-01-31", firstDue: "2026-02-28")
  lent.payments = [Payment(installment: 2, date: "2026-03-28", principal: 2000, interest: 100)]
  lent.receipts = [LentReceipt(installment: 1, received: false, deferredDate: "2026-09-30", note: "未收延期", attachmentSources: [hash], reminderAt: Date(timeIntervalSince1970: 1782864000)), LentReceipt(installment: 3, received: true, receivedDate: "2026-04-29", note: "已收")]
  ledger.loans.append(lent)
  for method in [RepaymentMethod.lumpSum, .interestOnly] {
    var loan = Loan(owner: owner, person: "随借随还-" + method.rawValue, direction: .borrowed, principal: 1000000, annualRate: 12, months: 12, method: method, start: "2026-01-01", firstDue: "2026-02-01")
    loan.onDemand = true
    loan.payments = [Payment(installment: method == .lumpSum ? 1 : 0, date: "2026-02-15", principal: 300000, interest: 0)]
    ledger.loans.append(loan)
  }
  for upfront in [false, true] {
    var loan = Loan(owner: owner, person: "信用卡-\(upfront)", direction: .borrowed, principal: 100001, annualRate: 0, months: 12, method: .principal, start: "2026-01-01", firstDue: "2026-02-01")
    loan.creditCard = CreditCardInstallment(totalFee: 1001, feeUpfront: upfront)
    ledger.loans.append(loan)
  }
  var card = Asset(owner: owner, account: "测试银行", name: "信用卡未分期", kind: .debt)
  card.creditCardAccount = CreditCardAccount(statementDay: 5, repaymentDay: 25)
  ledger.assets.append(card)
  ledger.put(Valuation(asset: card.id, date: "2026-08-31", value: 88000))
  var personal = Loan(owner: owner, person: "亲友借款", direction: .borrowed, principal: 1000000, annualRate: 0, months: 1, method: .lumpSum, start: "2026-01-01", firstDue: "2026-12-31")
  personal.personalBorrowing = true; personal.agreedInterest = 50000
  personal.payments = [Payment(installment: 1, date: "2026-03-01", principal: 200000, interest: 10000)]
  ledger.loans.append(personal)
  for closed in [false, true] {
    var fixed = Loan(owner: owner, person: "固定月息-\(closed)", direction: .lent, principal: 1000000, annualRate: 0, months: 12, method: .interestOnly, start: "2026-01-01", firstDue: "2026-02-01")
    fixed.onDemand = true; fixed.fixedMonthlyInterest = 30000
    fixed.payments = [Payment(installment: 0, date: "2026-02-08", principal: 200000, interest: 0), Payment(installment: 2, date: "2026-02-10", principal: 0, interest: 3000)]
    if closed { fixed.payments.append(Payment(installment: 0, date: "2026-02-15", principal: 800000, interest: 0)) }
    ledger.loans.append(fixed)
  }
  for scenario in ["普通", "延期", "部分", "提前", "未来"] {
    var accrued = Loan(owner: owner, person: "按期计息-" + scenario, direction: .lent, principal: 120000, annualRate: 12, months: 3, method: .interestOnly, start: "2026-01-01", firstDue: "2026-02-01")
    if scenario != "普通" { accrued.receipts = [LentReceipt(installment: 1, received: false, deferredDate: "2026-09-30")] }
    if scenario == "部分" { accrued.payments = [Payment(installment: 1, date: "2026-02-01", principal: 0, interest: 400)] }
    if scenario == "提前" { accrued.payments = [Payment(installment: 2, date: "2026-02-01", principal: 0, interest: 1200)] }
    if scenario == "未来" { accrued.payments = [Payment(installment: 2, date: "2026-03-01", principal: 0, interest: 400)] }
    ledger.loans.append(accrued)
  }
  var backup = LedgerBackup(ledger: ledger, images: [hash + ".png": image])
  backup.classificationSettings = Data(#"{"online":false,"keywords":{"测试":"科技"}}"#.utf8)
  try backup.write(to: directory.appendingPathComponent("mac.oneledger"))
  return ledger
}

let arguments = CommandLine.arguments
if arguments.count == 3 && arguments[1] == "--verify" {
  let backup = try LedgerBackup.read(from: URL(fileURLWithPath: arguments[2]))
  try backup.validate()
  print("Swift successfully decoded and validated Windows backup: \(backup.ledger.assets.count) assets, \(backup.ledger.loans.count) loans, \(backup.images.count) originals")
} else {
  let reuse = arguments.count == 3 && arguments[1] == "--refresh"
  let directory = URL(fileURLWithPath: arguments.count > 1 ? arguments.last! : "Windows/OneLedger.Core.Tests/Fixtures")
  var ledger = Ledger()
  if reuse {
    // Regenerate expectations from the same fixture to expose changes in Swift behaviour.
    let backup = try LedgerBackup.read(from: directory.appendingPathComponent("mac.oneledger"))
    try backup.validate()
    ledger = backup.ledger
  } else {
    ledger = try createFixture(in: directory)
  }
  let owner = ledger.people[0].id
  let dates = ["2025-12-31", "2026-01-01", "2026-01-16", "2026-02-01", "2026-02-15", "2026-03-01", "2026-08-31", "2027-01-31"]
  let loanExpected = ledger.loans.flatMap { loan in dates.map { day in let snapshot = LoanSnapshot(loan: loan, on: day)
    return ExpectedLoan(id: loan.id, on: day, schedule: snapshot.schedule, remaining: loan.remaining(on: day), balancePrincipal: snapshot.balance.principal, balanceInterest: snapshot.balance.interest, paidPrincipal: snapshot.paidPrincipal, paidInterest: snapshot.paidInterest, unpaidDueInterest: snapshot.unpaidDueInterest, pending: snapshot.pending.map { ExpectedPending(number: $0.installment.number, date: $0.date, principal: $0.principal, interest: $0.interest, unscheduled: $0.unscheduled) }) } }
  let totalsExpected = dates.flatMap { day in ([nil] + ledger.people.map { Optional($0.id) }).map { person -> ExpectedTotals in
    let t = ledger.totals(owner: person, on: day); return ExpectedTotals(on: day, owner: person, assets: t.assets, debt: t.debt, net: t.net)
  } }
  let monthExpected = ["2026-07", "2026-08", "2026-09"].map { month -> ExpectedMonth in
    let m = ledger.month(month, owner: owner); return ExpectedMonth(month: month, owner: owner, value: m.value, cost: m.cost, holdingGain: m.holdingGain, netIn: m.netIn, profit: m.profit, missing: m.missing)
  }
  let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
  try encoder.encode(Expectations(loans: loanExpected, totals: totalsExpected, months: monthExpected)).write(to: directory.appendingPathComponent("mac-expected.json"))
  print("Generated synthetic Mac compatibility fixtures")
}
