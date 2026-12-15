import Foundation

/// Full obligations assigned to a month, independent of whether they are paid.
/// Paid means the portion of these obligations already covered as of the snapshot date,
/// including explicitly recorded, prepaid and default-settled installments.
public struct LoanMonthlyCollection {
  public let month: String
  public let principal: Int64
  public let interest: Int64
  public let paid: Int64
  public var total: Int64 { principal + interest }
  public var remaining: Int64 { total - paid }

  public init(snapshots: [LoanSnapshot], month: String, direction: LoanDirection = .lent) {
    self.month = month
    var principal: Int64 = 0, interest: Int64 = 0, paid: Int64 = 0
    for snapshot in snapshots where !snapshot.loan.isArchived && snapshot.loan.direction == direction && (direction == .borrowed || snapshot.loan.recognizesPrincipal(on: snapshot.date)) {
      let loan = snapshot.loan
      let rows = snapshot.reportingSchedule
      let payments = Dictionary(grouping: snapshot.payments.filter {
        !loan.isDatedSingle || $0.date >= loan.firstDue
      }, by: \.installment)
      for row in rows {
        guard !loan.isOnDemand || (loan.hasMonthlyOnDemandInterest && row.number > 0),
          Self.collectionMonth(loan: loan, row: row) == month else { continue }
        principal += row.principal; interest += row.interest
        if row.number < 0 {
          paid += row.total
          continue
        }
        let actual = payments[row.number] ?? []
        paid += min(row.principal, actual.reduce(0) { $0 + $1.principal })
          + min(row.interest, actual.reduce(0) { $0 + $1.interest })
      }
    }
    self.principal = principal; self.interest = interest; self.paid = paid
  }
  /// Full plan rows, used to keep fully paid people/months visible in the monthly view.
  public static func scheduledItems(snapshots: [LoanSnapshot], direction: LoanDirection = .lent, in month: String? = nil) -> [LoanDue] {
    snapshots.filter { !$0.loan.isArchived && $0.loan.direction == direction && $0.loan.recognizesPrincipal(on: $0.date) }.flatMap { snapshot in
      let loan = snapshot.loan
      let contract = (loan.borrowingTitle.isEmpty ? "" : loan.borrowingTitle + " · ") + loan.repaymentDescription + " · 原本金 " + Money.format(loan.principal)
      return snapshot.reportingSchedule.compactMap { row -> LoanDue? in
        guard !loan.isOnDemand || (loan.hasMonthlyOnDemandInterest && row.number > 0) else { return nil }
        let date = loan.dueDate(for: row)
        let reportingMonth = direction == .lent ? collectionMonth(loan: loan, row: row) : String(date.prefix(7))
        guard month == nil || month == reportingMonth else { return nil }
        return LoanDue(loan: loan.id, person: loan.person, installment: row.number,
          date: date, principal: row.principal, interest: row.interest,
          contract: contract,
          totalInstallments: loan.isOnDemand ? nil : (loan.method == .lumpSum ? 1 : loan.months),
          collectionMonth: reportingMonth)
      }
    }
  }

  /// Callable monthly interest belongs to the month in which its interest period starts.
  /// Keep contractual due dates untouched for repayment schedules and daily accrual.
  static func collectionMonth(loan: Loan, row: Installment) -> String {
    let date = loan.hasMonthlyOnDemandInterest && row.number > 0
      ? (row.number == 1 ? loan.start : Day.addMonths(loan.firstDue, row.number - 2))
      : loan.dueDate(for: row)
    return String(date.prefix(7))
  }
}

extension LoanSnapshot {
  /// Negative numbers identify actual early transfers only in reports. The stored
  /// contract and its payments still have exactly one installment.
  var reportingSchedule: [Installment] {
    guard loan.isDatedSingle, var remainder = schedule.first else { return schedule }
    var rows: [Installment] = []
    for payment in payments where payment.date < loan.firstDue {
      rows.append(Installment(number: -rows.count - 1, date: payment.date,
        principal: payment.principal, interest: payment.interest))
      remainder.principal -= payment.principal
      remainder.interest -= payment.interest
    }
    if rows.isEmpty { return schedule }
    if remainder.total > 0 {
      remainder.date = loan.firstDue
      rows.append(remainder)
    }
    return rows
  }
}
