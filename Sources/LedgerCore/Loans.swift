import Foundation

public enum LoanDirection: String, Codable, CaseIterable, Identifiable {
  case lent = "借出"
  case borrowed = "借入"
  public var id: String { rawValue }
}
public enum RepaymentMethod: String, Codable, CaseIterable, Identifiable {
  case interestOnly = "先息后本"
  case annuity = "等额本息"
  case principal = "等额本金"
  case lumpSum = "一次性本息"
  public var id: String { rawValue }
}
public struct Installment: Codable, Identifiable, Hashable {
  public var number: Int
  public var date: String
  public var principal: Int64
  public var interest: Int64
  public var id: Int { number }
  public var total: Int64 { principal + interest }
}
public struct Payment: Codable, Identifiable, Hashable {
  public var id = UUID()
  public var installment: Int
  public var date: String
  public var principal: Int64
  public var interest: Int64
  public init(installment: Int, date: String, principal: Int64, interest: Int64) {
    self.installment = installment
    self.date = date
    self.principal = principal
    self.interest = interest
  }
}
public struct Loan: Codable, Identifiable, Hashable {
  public var id: UUID
  public var owner: UUID
  public var person: String
  public var borrowingName: String? = nil
  public var borrowingTitle: String { borrowingName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
  public var direction: LoanDirection
  public var principal: Int64
  public var annualRate: Decimal
  public var months: Int
  public var method: RepaymentMethod
  public var start: String
  public var firstDue: String
  public var note: String
  public var payments: [Payment]
  public var archivedOn: String? = nil
  public var isArchived: Bool { archivedOn != nil }
  public var displayOrder: Int? = nil
  public var attachmentSources: [String]? = nil
  public var receipts: [LentReceipt]? = nil
  public var creditCard: CreditCardInstallment? = nil
  public var personalBorrowing: Bool? = nil
  public var agreedInterest: Int64? = nil
  public var fixedMonthlyInterest: Int64? = nil
  public var introductoryInterest: IntroductoryInterest? = nil
  public var isPersonalBorrowing: Bool { direction == .borrowed && personalBorrowing == true }
  public var onDemand: Bool? = nil
  public var isOnDemand: Bool { (method == .lumpSum || method == .interestOnly) && onDemand == true }
  public init(
    id: UUID = UUID(), owner: UUID, person: String, direction: LoanDirection, principal: Int64,
    annualRate: Decimal, months: Int, method: RepaymentMethod, start: String, firstDue: String,
    note: String = "", payments: [Payment] = []
  ) {
    self.id = id
    self.owner = owner
    self.person = person
    self.direction = direction
    self.principal = principal
    self.annualRate = annualRate
    self.months = months
    self.method = method
    self.start = start
    self.firstDue = firstDue
    self.note = note
    self.payments = payments
  }
  public func validate() throws {
    guard !person.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, principal > 0,
      principal <= 100_000_000_000_000, annualRate.isFinite, annualRate >= 0, annualRate <= 100,
      (1...360).contains(months), Day.date(start) != nil, Day.date(firstDue) != nil,
      ((isOnDemand && method == .lumpSum) || firstDue > start)
    else { throw LedgerError.invalid("请核对借贷金额、利率、期数和日期；首次还款日须晚于起息日") }
    var rate = annualRate
    var rounded = Decimal()
    NSDecimalRound(&rounded, &rate, 6, .plain)
    guard rounded == annualRate, Set(payments.map(\.id)).count == payments.count else {
      throw LedgerError.invalid("利率最多保留六位小数，还款记录不能重复")
    }
    guard onDemand != true || ((method == .lumpSum || method == .interestOnly) && creditCard == nil) else { throw LedgerError.invalid("随借随还支持先息后本或一次性本息") }
    guard personalBorrowing != true || (direction == .borrowed && creditCard == nil) else {
      throw LedgerError.invalid("个人借入不能同时记录为机构分期")
    }
    if let archivedOn, Day.date(archivedOn) == nil { throw LedgerError.invalid("归档日期无效") }
    try validateIntroductoryInterest()
    if let fixedMonthlyInterest {
      guard direction == .lent, hasMonthlyOnDemandInterest, annualRate == 0, creditCard == nil,
        fixedMonthlyInterest > 0, fixedMonthlyInterest <= principal else {
        throw LedgerError.invalid("每月固定利息适用于借出的先息后本、随借随还，金额须大于零且不超过本金")
      }
    }
    if let agreedInterest {
      guard isPersonalBorrowing, method == .lumpSum, annualRate == 0,
        agreedInterest >= 0, agreedInterest <= principal else {
        throw LedgerError.invalid("固定利息适用于个人借入的一次性还款，金额应在零至本金之间")
      }
    }
    if let card = creditCard {
      guard direction == .borrowed, method != .lumpSum, card.totalFee >= 0, card.totalFee <= principal else { throw LedgerError.invalid("信用卡分期手续费应在零至本金之间") }
    }
    var principalLeft = principal
    for p in payments {
      let validInstallment = hasMonthlyOnDemandInterest
        ? (p.installment == 0 ? p.interest == 0 : (1...1200).contains(p.installment) && p.principal == 0)
        : (1...(method == .lumpSum ? 1 : months)).contains(p.installment)
      guard validInstallment, p.principal >= 0, p.interest >= 0,
        p.principal <= principal, p.interest <= principal,
        p.principal + p.interest > 0, Day.date(p.date) != nil, p.date >= start
      else { throw LedgerError.invalid("还款记录无效") }
      guard p.principal <= principalLeft else { throw LedgerError.invalid("实收付本金不能超过尚未结清的本金") }
      principalLeft -= p.principal
    }
    try validateReceipts()
    let planned = schedule
    guard payments.allSatisfy({ payment in planned.contains { $0.number == payment.installment } }) else {
      throw LedgerError.invalid("收付款对应的期数已不存在，请核对日期和本金归还记录")
    }
    for row in planned {
      var principalLeft = row.principal
      var interestLeft = row.interest
      for p in payments where p.installment == row.number {
        guard p.principal <= principalLeft, p.interest <= interestLeft else {
          throw LedgerError.invalid("实收付金额不能超过该期未结清的本金或利息")
        }
        principalLeft -= p.principal
        interestLeft -= p.interest
      }
    }
  }
  public var schedule: [Installment] { schedule(on: Day.today) }
  public func schedule(on date: String) -> [Installment] {
    guard months > 0, months <= 360 else { return [] }
    if let creditCard { return creditCard.schedule(principal: principal, months: months, firstDue: firstDue) }
    if hasMonthlyOnDemandInterest { return monthlyOnDemandSchedule(on: date) }
    if method == .lumpSum { return [singleSettlement(on: date)] }
    let introductoryMonths = introductoryInterest?.months ?? 0
    guard introductoryMonths >= 0, introductoryMonths < months else { return [] }
    let repaymentMonths = months - introductoryMonths
    let r = annualRate / 1200
    var growth = Decimal(1)
    for _ in 0..<repaymentMonths { growth *= 1 + r }
    let fixed: Int64 =
      r == 0
      ? Money.round(Decimal(principal) / Decimal(repaymentMonths))
      : Money.round(Decimal(principal) * r * growth / (growth - 1))
    var remaining = principal
    return (1...months).map { i in
      if i <= introductoryMonths, let introductoryInterest {
        return Installment(number: i, date: Day.addMonths(firstDue, i - 1), principal: 0,
          interest: Money.round(Decimal(principal) * introductoryInterest.annualRate / 1200))
      }
      let interest = Money.round(Decimal(method == .interestOnly ? principal : remaining) * r)
      let p: Int64
      if i == months {
        p = remaining
      } else {
        switch method {
        case .interestOnly, .lumpSum: p = 0
        case .principal: p = min(remaining, Money.round(Decimal(principal) / Decimal(repaymentMonths)))
        case .annuity: p = min(remaining, max(0, fixed - interest))
        }
      }
      remaining -= p
      return Installment(
        number: i, date: Day.addMonths(firstDue, i - 1), principal: p, interest: interest)
    }
  }
  /// A recorded loan lent is already owed; its start date controls interest, not principal recognition.
  public func recognizesPrincipal(on date: String) -> Bool {
    !isArchived && (direction == .lent || date >= start)
  }
  public func remaining(on date: String = Day.today) -> Int64 {
    guard recognizesPrincipal(on: date) else { return 0 }
    return principal - effectivePayments(on: date).reduce(0, { $0 + $1.principal })
  }
  public func outstanding(_ row: Installment, on date: String = Day.today) -> (principal: Int64, interest: Int64) {
    let ps = effectivePayments(on: date).filter { $0.installment == row.number }
    return (
      max(0, row.principal - ps.reduce(0, { $0 + $1.principal })),
      max(0, row.interest - ps.reduce(0, { $0 + $1.interest }))
    )
  }
  public var next: Installment? {
    let paid = Dictionary(grouping: effectivePayments(), by: \.installment)
    return schedule.sorted { dueDate(for: $0) < dueDate(for: $1) }.first { row in
      row.total > (paid[row.number] ?? []).reduce(0) { $0 + $1.principal + $1.interest }
    }
  }
  public var closed: Bool { next == nil }
}
