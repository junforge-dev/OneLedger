import Charts
import LedgerCore
import SwiftUI

struct InvestmentMixCharts: View {
  let store: LedgerStore
  let month: String
  private struct Slice: Identifiable {
    var name: String
    var value: Int64
    var gain: Int64?
    var id: String { name }
  }
  private var slices: [Slice] {
    store.ledger.categories.map { category in
      let value = store.ledger.month(month, owner: store.owner, category: category)
      return Slice(name: category, value: value.value, gain: value.holdingGain)
    }.filter { $0.value > 0 }.sorted { $0.value > $1.value }
  }
  var body: some View {
    let slices = slices
    HStack(alignment: .top, spacing: 20) {
      Panel("持仓占比") {
        if slices.isEmpty { Text("暂无持仓数据").foregroundStyle(.secondary).frame(height: 210) }
        else {
          Chart(slices) { slice in
            SectorMark(angle: .value("金额", Double(slice.value) / 100), innerRadius: .ratio(0.65), angularInset: 2)
              .foregroundStyle(by: .value("方向", slice.name)).cornerRadius(3)
          }.chartForegroundStyleScale(domain: slices.map(\.name), range: slices.map { Palette.category($0.name) })
            .frame(height: 210)
            .ledgerHover(slices.map { ChartHoverItem($0.name, [("持有金额", $0.value), ("持仓收益", $0.gain)], weight: Double($0.value)) }, axis: .donut)
        }
      }.frame(maxWidth: .infinity)
      Panel("持仓收益") {
        Chart(slices) { slice in
          if let gain = slice.gain {
            BarMark(x: .value("收益", Double(gain) / 100), y: .value("方向", slice.name))
              .foregroundStyle(Palette.gain(gain))
          }
        }.frame(height: 210)
          .ledgerHover(slices.map { ChartHoverItem($0.name, [("持仓收益", $0.gain)]) }, axis: .y)
      }.frame(maxWidth: .infinity)
    }
  }
}

struct AssetMixCharts: View {
  let totals: Totals
  let month: String
  private struct Slice: Identifiable { var name: String; var value: Int64; var color: Color; var id: String { name } }
  private var slices: [Slice] {
    let t = totals
    return [Slice(name: "基金", value: t.funds, color: LedgerTheme.violet.color), Slice(name: "现金", value: t.cash, color: LedgerTheme.jade.color),
      Slice(name: "养老金", value: t.pension, color: LedgerTheme.ocean.color), Slice(name: "借出本金", value: t.lent, color: LedgerTheme.rose.color),
      Slice(name: "黄金及其他", value: t.other, color: LedgerTheme.amber.color)].filter { $0.value > 0 }
  }
  var body: some View {
    let slices = slices
    Panel("资产分布", subtitle: month) {
      HStack(spacing: 32) {
        Chart(slices) { slice in
          SectorMark(angle: .value("金额", Double(slice.value) / 100), innerRadius: .ratio(0.68), angularInset: 2)
            .foregroundStyle(slice.color).cornerRadius(3)
        }.frame(width: 220, height: 210)
          .ledgerHover(slices.map { ChartHoverItem($0.name, [("资产金额", $0.value)], weight: Double($0.value)) }, axis: .donut, innerRadius: 0.68)
        VStack(spacing: 14) {
          ForEach(slices) { slice in
            HStack {
              Circle().fill(slice.color).frame(width: 8, height: 8)
              Text(slice.name)
              Text((Double(slice.value) / Double(max(1, totals.assets))).formatted(.percent.precision(.fractionLength(1))))
                .foregroundStyle(.secondary)
              Spacer()
              Text(Money.format(slice.value)).monospacedDigit()
            }.font(.callout)
          }
        }.frame(maxWidth: .infinity)
      }
    }
  }
}
