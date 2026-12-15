import Charts
import LedgerCore
import SwiftUI

struct PensionHistoryView: View {
  let points: [PensionHistoryPoint]
  var endingMonth: String = String(Day.today.prefix(7))
  @State private var metric = 0
  @State private var all = false
  private var visible: [PensionHistoryPoint] {
    let start = String(Day.addMonths(endingMonth + "-01", -11).prefix(7))
    return all ? points : points.filter { $0.month >= start && $0.month <= endingMonth }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 24) {
      if points.count > 1 || visible.isEmpty {
      Panel("养老金走势") {
        HStack {
          LedgerSegments(title: "走势指标", selection: $metric, options: [(0, "金额与本金"), (1, "持仓收益")]).frame(width: 280)
          Spacer()
          LedgerSegments(title: "历史范围", selection: $all, options: [(false, "近 12 个月"), (true, "全部")]).frame(width: 220)
        }
        if visible.isEmpty || (metric == 1 && visible.allSatisfy({ $0.gain == nil })) {
          Text(visible.isEmpty ? "尚无该时段的持仓记录" : "此时段尚未登记持仓收益").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 180)
        } else {
          Chart(visible) { point in
            if metric == 0 {
              LineMark(x: .value("月份", point.month), y: .value("金额", Double(point.value) / 100))
                .foregroundStyle(by: .value("指标", "总金额"))
              PointMark(x: .value("月份", point.month), y: .value("金额", Double(point.value) / 100))
                .foregroundStyle(by: .value("指标", "总金额"))
              if let cost = point.cost {
                LineMark(x: .value("月份", point.month), y: .value("金额", Double(cost) / 100))
                  .foregroundStyle(by: .value("指标", "本金"))
                  .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 4]))
                PointMark(x: .value("月份", point.month), y: .value("金额", Double(cost) / 100))
                  .foregroundStyle(by: .value("指标", "本金"))
              }
            } else if let gain = point.gain {
              BarMark(x: .value("月份", point.month), y: .value("持仓收益", Double(gain) / 100), width: .fixed(26))
                .foregroundStyle(Palette.gain(gain))
            }
          }.chartForegroundStyleScale(["总金额": Palette.accent, "本金": Color.secondary])
            .ledgerAmountAxis().frame(height: 220)
            .ledgerHover(visible.map { ChartHoverItem($0.month, metric == 0 ? [("总金额", $0.value), ("本金", $0.cost)] : [("持仓收益", $0.gain)]) })
        }
      }
      }
      DetailSection("月度持仓记录 · \(visible.count) 个月") {
        Grid(alignment: .trailing, horizontalSpacing: 22, verticalSpacing: 22) {
          GridRow {
            Text("月份"); Text("总金额"); Text("本金"); Text("持仓收益"); Text("收益较上次记录")
          }.font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
          ForEach(visible.reversed()) { point in
            GridRow {
              Text(point.month)
              MoneyLabel(value: point.value)
              MoneyLabel(value: point.cost)
              MoneyLabel(value: point.gain)
              MoneyLabel(value: change(point))
            }.font(.system(size: 15))
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }
    }
  }
  private func change(_ point: PensionHistoryPoint) -> Int64? {
    guard let index = points.firstIndex(where: { $0.id == point.id }), index > 0,
      let current = point.gain, let previous = points[index - 1].gain else { return nil }
    return current - previous
  }
}
