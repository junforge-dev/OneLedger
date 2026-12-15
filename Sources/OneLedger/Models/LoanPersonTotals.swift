import LedgerCore

/// Uses cached snapshots so expanding a person never regenerates repayment schedules.
struct LoanPersonTotals {
  let count: Int
  let archivedCount: Int
  let originalPrincipal: Int64
  let paidTotal: Int64
  let paidInterest: Int64
  let remainingPrincipal: Int64
  let accruedInterest: Int64
  /// Received interest (including default-settled history) plus accrued, uncollected interest.
  var earnedInterest: Int64 { paidInterest + accruedInterest }
  let unpaidInterest: Int64
  let includesFees: Bool
  let scheduledMonth: LoanMonthlyCollection
  let currentMonth: LoanDuePeriod
  let earlierUnpaid: Int64

  /// The record filter scopes the balances and count. The monthly amount still
  /// includes every obligation of this person, even one already settled this month.
  init(snapshots history: [LoanSnapshot], status: LoanRecordStatus? = nil) {
    let visible = status.map { status in history.filter { LoanRecordStatus($0) == status } } ?? history
    let date = history.first?.date ?? Day.today
    count = visible.count
    archivedCount = visible.filter { $0.loan.isArchived }.count
    let snapshots = visible.filter { !$0.loan.isArchived }
    let forecast = LoanForecast(snapshots: snapshots, direction: snapshots.first?.loan.direction ?? .lent, on: date)
    scheduledMonth = LoanMonthlyCollection(snapshots: history, month: forecast.current.month, direction: history.first?.loan.direction ?? .lent)
    currentMonth = forecast.current
    earlierUnpaid = forecast.overdue.items.filter { $0.date < forecast.current.month + "-01" }.reduce(0) { $0 + $1.total }
    originalPrincipal = snapshots.filter { $0.loan.recognizesPrincipal(on: $0.date) }.reduce(0) { $0 + $1.loan.principal }
    paidTotal = snapshots.reduce(0) { $0 + $1.paidTotal }
    paidInterest = snapshots.reduce(0) { $0 + $1.paidInterest }
    remainingPrincipal = snapshots.reduce(0) { $0 + $1.balance.principal }
    accruedInterest = snapshots.filter { $0.loan.direction == .lent }.reduce(0) { $0 + $1.balance.interest }
    unpaidInterest = snapshots.reduce(0) { $0 + $1.unpaidDueInterest }
    includesFees = snapshots.contains { $0.loan.creditCard != nil }
  }
}
