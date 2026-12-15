import Charts
import LedgerCore
import SwiftUI

struct HouseholdTrend: View {
  let store: LedgerStore
  private var months: [String] {
    let today = Day.today
    return (-11...0).map { String(Day.addMonths(today, $0).prefix(7)) }
  }
  private var firstRecord: String? {
    (store.ledger.valuations.map(\.date) + store.ledger.loans.map(\.start)).min()
  }
  private var visibleMonths: [String] {
    guard let firstRecord else { return [] }
    return months.filter { $0 >= String(firstRecord.prefix(7)) }
  }
  var body: some View {
    if visibleMonths.count > 1 {
    Panel("全部账本 · 月度资产", subtitle: "最近 12 个月") {
        Chart(visibleMonths, id: \.self) { month in
          let total = store.ledger.totals(owner: nil, on: min(Day.monthEnd(month), Day.today))
          LineMark(x: .value("月份", month), y: .value("金额", Double(total.assets) / 100))
            .foregroundStyle(by: .value("指标", "资产"))
          LineMark(x: .value("月份", month), y: .value("金额", Double(total.net) / 100))
            .foregroundStyle(by: .value("指标", "净资产"))
          PointMark(x: .value("月份", month), y: .value("金额", Double(total.net) / 100))
            .foregroundStyle(by: .value("指标", "净资产"))
          BarMark(x: .value("月份", month), y: .value("金额", Double(total.debt) / 100))
            .foregroundStyle(by: .value("指标", "负债"))
        }.chartForegroundStyleScale(["资产": Color.blue, "净资产": Palette.accent, "负债": Color.orange.opacity(0.5)])
          .ledgerAmountAxis().frame(height: 240)
          .ledgerHover(visibleMonths.map { month in
            let t = store.ledger.totals(owner: nil, on: min(Day.monthEnd(month), Day.today))
            return ChartHoverItem(month, [("总资产", t.assets), ("净资产", t.net), ("总负债", t.debt)])
          })
    }
    }
  }
}
