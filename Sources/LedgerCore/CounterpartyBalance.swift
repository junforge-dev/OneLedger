import Foundation

public struct CounterpartyBalance: Identifiable {
  public let person: String
  public let lentPrincipal: Int64
  public let lentInterest: Int64
  public let borrowedPrincipal: Int64
  public let borrowedInterest: Int64
  public var id: String { person }
  public var receivable: Int64 { lentPrincipal + lentInterest }
  public var payable: Int64 { borrowedPrincipal + borrowedInterest }
}
extension Loan {
  /// Lent balances include earned, uncollected interest only; repayment plans still show full installments.
  public func balanceDue(on date: String = Day.today) -> (principal: Int64, interest: Int64) {
    guard recognizesPrincipal(on: date) else { return (0, 0) }
    let planned = schedule(on: date)
    return balanceDue(on: date, schedule: planned, payments: effectivePayments(on: date, schedule: planned))
  }
  func balanceDue(on date: String, schedule: [Installment], payments: [Payment]) -> (principal: Int64, interest: Int64) {
    guard start <= date else { return (direction == .lent ? principal : 0, 0) }
    let rows = hasMonthlyOnDemandInterest ? monthlyOnDemandSchedule(on: date, closingOn: date) : schedule
    let payments = Dictionary(grouping: payments, by: \.installment)
    let balance = rows.reduce((principal: Int64(0), interest: Int64(0))) { total, row in
      let actual = payments[row.number] ?? []
      let left = (principal: max(0, row.principal - actual.reduce(0) { $0 + $1.principal }),
                  interest: max(0, row.interest - actual.reduce(0) { $0 + $1.interest }))
      return (total.principal + left.principal, total.interest + left.interest)
    }
    return (balance.principal, direction == .lent && !hasMonthlyOnDemandInterest
      ? unpaidAccruedInterest(on: date, schedule: schedule, payments: Array(payments.values.joined()))
      : balance.interest)
  }

  /// Accrual is assigned to its own installment before subtracting receipts.
  /// This preserves unpaid/deferred older interest and avoids counting prepaid interest twice.
  private func unpaidAccruedInterest(on date: String, schedule: [Installment], payments: [Payment]) -> Int64 {
    let paid = Dictionary(grouping: payments, by: \.installment)
    let accrued: [Installment]
    if hasMonthlyOnDemandInterest {
      accrued = monthlyOnDemandSchedule(on: date, closingOn: date)
    } else if method == .lumpSum {
      accrued = [singleSettlement(on: date, accruingThrough: date)]
    } else {
      accrued = schedule.map { row in
        let periodStart = row.number == 1 ? start : Day.addMonths(firstDue, row.number - 2)
        guard date > periodStart, let a = Day.date(periodStart), let b = Day.date(row.date),
          let current = Day.date(min(date, row.date)) else {
          return Installment(number: row.number, date: row.date, principal: 0, interest: 0)
        }
        let days = max(1, Int(b.timeIntervalSince(a) / 86400))
        let elapsed = max(0, Int(current.timeIntervalSince(a) / 86400))
        let earned = Money.round(Decimal(row.interest) * Decimal(elapsed) / Decimal(days))
        return Installment(number: row.number, date: row.date, principal: 0, interest: earned)
      }
    }
    return accrued.reduce(0) { sum, row in
      sum + max(0, row.interest - (paid[row.number] ?? []).reduce(0) { $0 + $1.interest })
    }
  }
}
extension Ledger {
  public func counterpartyBalances(owner: UUID?, on date: String = Day.today) -> [CounterpartyBalance] {
    let scoped = loans.filter { (owner == nil || $0.owner == owner) && $0.recognizesPrincipal(on: date) }
    return CounterpartyBalance.grouping(scoped.map { LoanSnapshot(loan: $0, on: date) })
  }
}

extension CounterpartyBalance {
  /// Shares already-calculated snapshots with dashboard and forecast consumers.
  public static func grouping(_ snapshots: [LoanSnapshot]) -> [CounterpartyBalance] {
    Dictionary(grouping: snapshots.filter { $0.loan.recognizesPrincipal(on: $0.date) },
      by: { $0.loan.person.trimmingCharacters(in: .whitespacesAndNewlines) }).map { person, entries in
      var lent: (principal: Int64, interest: Int64) = (0, 0)
      var borrowed: (principal: Int64, interest: Int64) = (0, 0)
      for entry in entries {
        let left = entry.balance
        if entry.loan.direction == .lent { lent.principal += left.principal; lent.interest += left.interest }
        else { borrowed.principal += left.principal; borrowed.interest += left.interest }
      }
      return CounterpartyBalance(person: person, lentPrincipal: lent.principal, lentInterest: lent.interest,
        borrowedPrincipal: borrowed.principal, borrowedInterest: borrowed.interest)
    }.filter { $0.receivable > 0 || $0.payable > 0 }
      .sorted { $0.person.localizedStandardCompare($1.person) == .orderedAscending }
  }
}
