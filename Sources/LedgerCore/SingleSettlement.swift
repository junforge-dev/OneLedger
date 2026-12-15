import Foundation

extension Loan {
  /// Simple daily interest on outstanding principal; principal returned early stops accruing.
  public func singleSettlement(on date: String, accruingThrough cutoff: String? = nil) -> Installment {
    let contractEnd = isOnDemand ? max(start, date) : firstDue
    let end = min(contractEnd, cutoff.map { max(start, $0) } ?? contractEnd)
    let actual = payments.filter { $0.date <= end && $0.date <= date }.sorted { $0.date < $1.date }
    var balance = principal
    var cursor = start
    var accrued = Decimal.zero
    func interest(until day: String) -> Decimal {
      guard let a = Day.date(cursor), let b = Day.date(day) else { return 0 }
      let days = max(0, Int(b.timeIntervalSince(a) / 86400))
      return Decimal(balance) * annualRate * Decimal(days) / 36500
    }
    var settled: String?
    for payment in actual where payment.principal > 0 {
      accrued += interest(until: payment.date)
      balance = max(0, balance - payment.principal)
      cursor = payment.date
      if balance == 0 { settled = payment.date; break }
    }
    accrued += interest(until: end)
    let totalInterest = agreedInterest ?? Money.round(accrued)
    // Returning the principal alone does not bring the unpaid interest due early.
    if isDatedSingle && settled != nil && actual.reduce(0, { $0 + $1.interest }) < totalInterest {
      settled = nil
    }
    return Installment(number: 1, date: settled ?? end, principal: principal, interest: totalInterest)
  }

  public var isDatedSingle: Bool { method == .lumpSum && !isOnDemand }

  /// Use the same daily accrual and fixed-interest rules as the balance sheet.
  public func datedPayoff(on date: String, today: String = Day.today) throws -> Payment {
    guard isDatedSingle, !isArchived, !LoanSnapshot(loan: self, on: today).closed else {
      throw LedgerError.invalid("仅未结清的一次性定期借款可登记")
    }
    guard Day.date(date) != nil, date >= start, date <= today else {
      throw LedgerError.invalid("实际日期须在起息日和今天之间")
    }
    guard payments.allSatisfy({ $0.date <= date }) else {
      throw LedgerError.invalid("实际日期不能早于上次登记日期")
    }
    let quote = singleSettlement(on: date, accruingThrough: date)
    let remaining = outstanding(quote, on: date)
    return Payment(installment: 1, date: date, principal: remaining.principal, interest: remaining.interest)
  }

  public mutating func recordDatedPayment(_ payment: Payment, today: String = Day.today) throws {
    let limit = try datedPayoff(on: payment.date, today: today)
    guard payment.installment == 1, payment.principal <= limit.principal, payment.interest <= limit.interest else {
      throw LedgerError.invalid("金额超过该日剩余本金或应计利息")
    }
    var updated = self
    updated.payments.append(payment)
    try updated.validate()
    self = updated
  }
}
