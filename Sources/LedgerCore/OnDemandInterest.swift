import Foundation

extension Loan {
  public var hasMonthlyOnDemandInterest: Bool { isOnDemand && method == .interestOnly }

  /// Monthly interest and a separate, undated principal balance (installment zero).
  /// The horizon rolls forward; months is not a contractual maturity for this mode.
  func monthlyOnDemandSchedule(on date: String, closingOn: String? = nil) -> [Installment] {
    guard let first = Day.date(firstDue), let today = Day.date(date) else { return [] }
    let elapsed = Day.calendar.dateComponents([.month], from: first, to: today).month ?? 0
    let horizon = min(1200, max(12, elapsed + 13, payments.map(\.installment).max() ?? 0, receipts?.map(\.installment).max() ?? 0))
    let returns = payments.filter { $0.principal > 0 && $0.date <= date }.sorted { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }
    var returned: Int64 = 0
    let actualSettlement = returns.first { entry in returned += entry.principal; return returned >= principal }?.date
    let settled = closingOn.map { min($0, actualSettlement ?? $0) } ?? actualSettlement
    var rows: [Installment] = []
    for number in 1...horizon {
      let nominalEnd = Day.addMonths(firstDue, number - 1)
      let nominalStart = number == 1 ? start : Day.addMonths(firstDue, number - 2)
      if let settled, settled <= nominalStart { break }
      let end = min(nominalEnd, settled ?? nominalEnd)
      guard let a = Day.date(nominalStart), let b = Day.date(nominalEnd), let e = Day.date(end) else { continue }
      let days = max(1, Int(b.timeIntervalSince(a) / 86400))
      var balance = principal - returns.filter { $0.date <= nominalStart }.reduce(0) { $0 + $1.principal }
      var cursor = a
      var weighted = Decimal.zero
      for entry in returns where entry.date > nominalStart && entry.date <= end {
        guard let day = Day.date(entry.date) else { continue }
        weighted += Decimal(max(0, balance)) * Decimal(max(0, Int(day.timeIntervalSince(cursor) / 86400)))
        balance -= entry.principal; cursor = day
      }
      weighted += Decimal(max(0, balance)) * Decimal(max(0, Int(e.timeIntervalSince(cursor) / 86400)))
      // Fixed monthly agreements do not shrink after a partial principal return.
      // A final partial period ends when all principal is returned.
      let interest: Int64
      if let fixedMonthlyInterest {
        let elapsedDays = max(0, Int(e.timeIntervalSince(a) / 86400))
        interest = Money.round(Decimal(fixedMonthlyInterest) * Decimal(elapsedDays) / Decimal(days))
      } else {
        interest = Money.round(weighted * annualRate / 1200 / Decimal(days))
      }
      if interest > 0 || payments.contains(where: { $0.installment == number }) {
        rows.append(Installment(number: number, date: end, principal: 0, interest: interest))
      }
      if settled != nil && end == settled { break }
    }
    rows.append(Installment(number: 0, date: max(start, date), principal: principal, interest: 0))
    return rows
  }
}
