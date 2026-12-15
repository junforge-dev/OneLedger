import Foundation

/// Remaining scheduled cash flows as of a date, scoped to one book and direction.
public struct LoanDue: Identifiable {
  public var loan: UUID
  public var person: String
  public var installment: Int
  public var date: String
  public var principal: Int64
  public var interest: Int64
  public var contract: String = ""
  public var totalInstallments: Int? = nil
  public var isCurrent: Bool = false
  /// Reporting month; may differ from the contractual due date for monthly callable interest.
  public var collectionMonth: String? = nil
  public var total: Int64 { principal + interest }
  public var id: String { "\(loan)|\(installment)" }
}

public struct LoanDuePeriod {
  public var month: String
  public var items: [LoanDue]
  public init(month: String, items: [LoanDue]) { self.month = month; self.items = items }
  public var principal: Int64 { items.reduce(0) { $0 + $1.principal } }
  public var interest: Int64 { items.reduce(0) { $0 + $1.interest } }
  public var total: Int64 { principal + interest }
}

public enum LoanForecastRange: String, CaseIterable {
  case twoMonths = "本月及下月"
  case twelveMonths = "未来 12 个月"
  case all = "全部"
}

public struct LoanForecast {
  public var current: LoanDuePeriod
  public var next: LoanDuePeriod
  public var overdue: LoanDuePeriod
  public var future: [LoanDue]
  public var unscheduled: [LoanDue] = []
  public func periods(for range: LoanForecastRange) -> [LoanDuePeriod] {
    if range == .twoMonths { return [current, next] }
    let grouped = Dictionary(grouping: future, by: { max(current.month, String($0.date.prefix(7))) })
    let months = range == .twelveMonths
      ? (0..<12).map { String(Day.addMonths(current.month + "-01", $0).prefix(7)) }
      : Set(grouped.keys).union(current.items.isEmpty ? [] : [current.month]).sorted()
    return months.map { month in
      month == current.month ? current : LoanDuePeriod(month: month, items: grouped[month] ?? [])
    }
  }
}

extension Ledger {
  public func loanForecast(owner: UUID, direction: LoanDirection, on date: String = Day.today) -> LoanForecast {
    LoanForecast(snapshots: loans.filter { $0.owner == owner && $0.direction == direction && $0.recognizesPrincipal(on: date) }
      .map { LoanSnapshot(loan: $0, on: date) }, direction: direction, on: date)
  }
}

extension LoanForecast {
  public init(snapshots: [LoanSnapshot], direction: LoanDirection, on date: String) {
    let month = String(date.prefix(7))
    let nextMonth = String(Day.addMonths(month + "-01", 1).prefix(7))
    var due: [LoanDue] = []
    var unscheduled: [LoanDue] = []
    let monthEnd = Day.monthEnd(month)
    for snapshot in snapshots where !snapshot.loan.isArchived && snapshot.loan.direction == direction && snapshot.loan.recognizesPrincipal(on: date) {
      let loan = snapshot.loan
      let pending = snapshot.pending
      let current = pending.first { !$0.unscheduled }?.id
      let totalInstallments = loan.isOnDemand ? nil : (loan.method == .lumpSum ? 1 : loan.months)
      let contract = (loan.borrowingTitle.isEmpty ? "" : loan.borrowingTitle + " · ") + "原本金 " + Money.format(loan.principal) + " · " + (loan.creditCard == nil ? loan.repaymentDescription : "信用卡分期")
        + (loan.fixedMonthlyInterest.map { " · 每月利息 " + Money.format($0) } ?? "")
        + (loan.isOnDemand ? " · 随借随还" : "") + " · " + loan.start + (loan.isPersonalBorrowing ? " 借入" : " 起息")
      for row in pending {
        let item = LoanDue(loan: loan.id, person: loan.person, installment: row.id,
          date: row.date, principal: row.principal, interest: row.interest,
          contract: contract,
          totalInstallments: totalInstallments, isCurrent: row.unscheduled || row.id == current)
        if row.unscheduled { unscheduled.append(item) } else { due.append(item) }
      }
    }
    due.sort { ($0.date, $0.person, $0.id) < ($1.date, $1.person, $1.id) }
    self.init(
      current: LoanDuePeriod(month: month, items: due.filter { ($0.date >= month + "-01" || direction == .borrowed) && $0.date <= monthEnd }),
      next: LoanDuePeriod(month: nextMonth, items: due.filter { $0.date.hasPrefix(nextMonth + "-") }),
      overdue: LoanDuePeriod(month: "", items: direction == .borrowed ? [] : due.filter { $0.date < date }),
      future: due.filter { $0.date >= date || direction == .borrowed }, unscheduled: unscheduled)
  }
}
