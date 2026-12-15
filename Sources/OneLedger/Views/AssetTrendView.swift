import Charts
import LedgerCore
import SwiftUI

struct AssetTrendView: View {
  let store: LedgerStore
  let owner: UUID?
  var months: [String] {
    let ids = Set(store.ledger.assets.filter { owner == nil || $0.owner == owner }.map(\.id))
    let dates = store.ledger.valuations.filter { ids.contains($0.asset) }.map(\.date)
      + store.ledger.loans.filter { !$0.isArchived && (owner == nil || $0.owner == owner) }.map(\.start)
    guard let first = dates.min() else { return [] }
    let start = String(first.prefix(7))
    return (-11...0).map { String(Day.addMonths(store.assetMonth + "-01", $0).prefix(7)) }
      .filter { $0 >= start && store.ledger.hasReportableBalances(owner: owner, on: min(Day.monthEnd($0), store.currentDay)) }
  }
  var body: some View {
    let months = months
    let totals = Dictionary(uniqueKeysWithValues: months.map { ($0, store.ledger.totals(owner: owner, on: min(Day.monthEnd($0), store.currentDay))) })
    if months.count > 1 {
      Panel("净资产变化", subtitle: months[0] + " 至 " + store.assetMonth) {
        Chart(months, id: \.self) { month in
          let total = totals[month]!
          BarMark(x: .value("月份", month), y: .value("金额", Double(total.net) / 100))
            .foregroundStyle(Palette.accent.gradient).cornerRadius(4)
        }.ledgerAmountAxis().frame(height: 160)
          .ledgerHover(months.map { month in
            let t = totals[month]!
            return ChartHoverItem(month, [("净资产", t.net), ("总资产", t.assets), ("总负债", t.debt)])
          })
      }
    }
  }
}
