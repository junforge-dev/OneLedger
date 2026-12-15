import Foundation

/// All amounts and drill-down rows use the same reporting date as the asset balances.
public struct OverviewLoanMonth {
  public let receivable: LoanDuePeriod
  public let payable: LoanDuePeriod
  public let balances: [CounterpartyBalance]
  public let historical: Bool
  public let month: String

  public init(snapshots: [LoanSnapshot], on date: String, today: String) {
    let month = String(date.prefix(7))
    self.month = month
    historical = month < String(today.prefix(7))
    receivable = LoanDuePeriod(month: month, items: LoanMonthlyCollection.scheduledItems(snapshots: snapshots, in: month))
    // Closed months show the full contractual bill; the live month shows what is left to pay.
    payable = historical
      ? LoanDuePeriod(month: month, items: LoanMonthlyCollection.scheduledItems(snapshots: snapshots, direction: .borrowed, in: month))
      : LoanForecast(snapshots: snapshots, direction: .borrowed, on: date).current
    balances = CounterpartyBalance.grouping(snapshots).filter { $0.lentPrincipal > 0 || $0.borrowedPrincipal > 0 }
  }

  public func title(borrowed: Bool) -> String {
    let prefix = historical ? String(Int(month.suffix(2)) ?? 0) + " 月" : "本月"
    return prefix + (borrowed ? (historical ? "应还" : "待还") : "应收")
  }
}
