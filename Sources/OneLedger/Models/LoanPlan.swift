import LedgerCore

/// Use the same rows for a tile, its month sheet and the grouped range report.
/// Lending shows the full schedule, borrowing shows outstanding payments.
struct LoanPlan {
  let forecast: LoanForecast
  private let scheduled: [String: [LoanDue]]?

  init(snapshots: [LoanSnapshot], forecast: LoanForecast, borrowed: Bool) {
    self.forecast = forecast
    guard !borrowed else { scheduled = nil; return }
    let rows = LoanMonthlyCollection.scheduledItems(snapshots: snapshots)
    let current = Set((forecast.overdue.items + forecast.future).filter(\.isCurrent).map(\.id))
    scheduled = Dictionary(grouping: rows.map { row in
      var item = row
      item.isCurrent = current.contains(row.id)
      return item
    }, by: { $0.collectionMonth ?? String($0.date.prefix(7)) })
  }

  /// On the main page only build the two displayed months. The sheet needs the full schedule.
  static func month(_ month: String, snapshots: [LoanSnapshot]) -> LoanDuePeriod {
    LoanDuePeriod(month: month, items: LoanMonthlyCollection.scheduledItems(snapshots: snapshots, in: month))
  }

  private func period(_ pending: LoanDuePeriod) -> LoanDuePeriod {
    guard let scheduled else { return pending }
    return LoanDuePeriod(month: pending.month, items: scheduled[pending.month] ?? [])
  }

  func periods(_ range: LoanForecastRange) -> [LoanDuePeriod] {
    if range == .all, let scheduled {
      return scheduled.keys.filter { $0 >= forecast.current.month }.sorted().map {
        LoanDuePeriod(month: $0, items: scheduled[$0] ?? [])
      }
    }
    return forecast.periods(for: range).map(period)
  }
}
