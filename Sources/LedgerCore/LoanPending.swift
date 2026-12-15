import Foundation

public struct PendingLoanInstallment: Identifiable {
  public let installment: Installment
  public let date: String
  public let principal: Int64
  public let interest: Int64
  public let unscheduled: Bool
  public var id: Int { installment.number }
  public var total: Int64 { principal + interest }
}

extension Loan {
  /// Dated installments and callable principal are separate obligations.
  public func pendingInstallments(on date: String = Day.today) -> [PendingLoanInstallment] {
    let schedule = schedule(on: date)
    return pendingInstallments(schedule: schedule, payments: effectivePayments(on: date, schedule: schedule))
  }

  func pendingInstallments(schedule: [Installment], payments: [Payment]) -> [PendingLoanInstallment] {
    let paid = Dictionary(grouping: payments, by: \.installment)
    return schedule.compactMap { row in
      let payments = paid[row.number] ?? []
      let principal = max(0, row.principal - payments.reduce(0) { $0 + $1.principal })
      let interest = max(0, row.interest - payments.reduce(0) { $0 + $1.interest })
      guard principal + interest > 0 else { return nil }
      return PendingLoanInstallment(installment: row, date: dueDate(for: row), principal: principal,
        interest: interest, unscheduled: isOnDemand && (!hasMonthlyOnDemandInterest || row.number == 0))
    }.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
  }

  public func currentInstallment(on date: String = Day.today) -> PendingLoanInstallment? {
    let pending = pendingInstallments(on: date)
    return pending.first { !$0.unscheduled } ?? pending.first
  }
}
