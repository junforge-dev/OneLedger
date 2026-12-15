import Charts
import LedgerCore
import SwiftUI

struct MonthlyView: View {
  @Bindable var store: LedgerStore
  private var selected: String { store.assetMonth }
  @State private var category = "全部方向"
  @State private var mode = 0
  var firstAnalysisMonth: String? {
    let ids = Set(store.assets.filter { $0.kind == (mode == 2 ? .pension : .fund) && (mode == 2 || category == "全部方向" || $0.category == category) }.map(\.id))
    return store.ledger.valuations.filter { ids.contains($0.asset) }.map { String($0.date.prefix(7)) }.min()
  }
  var categoryValue: String? { category == "全部方向" || mode == 2 ? nil : category }
  private var hasSelectedRecords: Bool {
    if mode == 1 { return store.ledger.hasReportableBalances(owner: store.owner, on: store.assetDate) }
    return store.assets.contains {
      $0.kind == (mode == 2 ? .pension : .fund) && (mode == 2 || categoryValue == nil || $0.category == categoryValue)
        && store.assetValue($0.id) != nil
    }
  }
  var series: [MonthlyInvestment] {
    let ids = Set(store.assets.filter {
      $0.kind == (mode == 2 ? .pension : .fund) && (categoryValue == nil || $0.category == categoryValue)
    }.map(\.id))
    let recordedMonths = Set(store.ledger.valuations.filter {
      ids.contains($0.asset) && $0.date <= store.assetDate
    }.map { String($0.date.prefix(7)) })
    return chartMonths.filter { recordedMonths.contains($0) }.map {
      store.ledger.month($0, owner: store.owner, category: categoryValue, kind: mode == 2 ? .pension : .fund)
    }
  }
  var chartMonths: [String] {
    let start = max(firstAnalysisMonth ?? selected, String(Day.addMonths(selected + "-01", -11).prefix(7)))
    guard start <= selected else { return [] }
    return (0..<12).map { String(Day.addMonths(selected + "-01", -$0).prefix(7)) }.filter { $0 >= start }.reversed()
  }
  var result: MonthlyInvestment {
    store.ledger.month(
      selected, owner: store.owner, category: categoryValue, kind: mode == 2 ? .pension : .fund)
  }
  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 18) {
        PageTitle(title: "月度分析")
        HStack {
          LedgerSegments(title: "分析内容", selection: $mode,
            options: [(0, "基金本金与收益"), (1, "整体资产"), (2, "个人养老金")]).frame(maxWidth: 480)
          Spacer(minLength: 8)
          if mode == 0 {
            LedgerChoice(title: "投资方向", selection: $category,
              options: [("全部方向", "全部方向")] + store.ledger.categories.map { ($0, $0) },
              showsLabel: false).frame(width: 174)
          }
        }
        if !hasSelectedRecords {
          if mode == 1 {
            EmptyCard(title: "该月暂无资产记录", detail: "请选择其他月份。", icon: "calendar")
          } else {
            let kind: AssetKind = mode == 2 ? .pension : .fund
            let snapshot = store.displaySnapshot(for: kind)
            let values = store.assets.filter { $0.kind == kind && (categoryValue == nil || $0.category == categoryValue) }
              .compactMap { snapshot.values[$0.id] }
            if snapshot.month < selected && !values.isEmpty {
              EstimateBanner(store: store, source: snapshot.month)
              Metric(title: kind.rawValue + "估值", value: Money.format(values.reduce(0) { $0 + $1.value }))
            } else {
              EmptyCard(title: "该月暂无匹配的记录", detail: "请选择其他月份或调整筛选条件。", icon: "calendar")
            }
          }
        } else if mode == 1 { wealth }
        else if mode == 2 {
          let r = result
          HStack {
            Metric(title: "期末总金额", value: Money.format(r.value))
            Metric(title: "期末本金", value: r.cost.map(Money.format) ?? "待补充", emphasized: false)
            Metric(title: "期末持仓收益", value: r.holdingGain.map(Money.format) ?? "待补充", emphasized: false)
          }
          PensionHistoryView(points: store.ledger.pensionHistory(owner: store.owner, on: min(Day.monthEnd(selected), Day.today)), endingMonth: selected)
        } else { investments }
      }.padding(24)
    }
  }
  private var wealth: some View {
    VStack(spacing: 24) {
      let t = store.totals
      BalanceSummary(totals: t, date: store.assetDate)
      AssetTrendView(store: store, owner: store.owner)
      if t.assets > 0 { AssetMixCharts(totals: t, month: selected) }
    }
  }
  private var investments: some View {
    let series = series
    let visibleCategories = visibleCategories
    return VStack(alignment: .leading, spacing: 24) {
      let r = result
      HStack {
        Metric(title: "期末市值", value: Money.format(r.value))
        Metric(
          title: "期末持仓本金", value: r.cost.map(Money.format) ?? "待补充",
          emphasized: false)
        Metric(title: "期末持仓收益", value: r.holdingGain.map(Money.format) ?? "待补充", emphasized: false)
      }
      if series.count > 1 {
      HStack(alignment: .top, spacing: 20) {
        Panel("本金与市值", subtitle: "元") {
          Chart(series, id: \.month) { p in
            if let cost = p.cost {
              LineMark(x: .value("月份", p.month), y: .value("金额", Double(cost) / 100))
                .foregroundStyle(by: .value("指标", "本金"))
                .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 4]))
              PointMark(x: .value("月份", p.month), y: .value("金额", Double(cost) / 100))
                .foregroundStyle(by: .value("指标", "本金"))
            }
            LineMark(x: .value("月份", p.month), y: .value("金额", Double(p.value) / 100))
              .foregroundStyle(by: .value("指标", "市值"))
            PointMark(x: .value("月份", p.month), y: .value("金额", Double(p.value) / 100))
              .foregroundStyle(by: .value("指标", "市值"))
          }.chartForegroundStyleScale(["本金": Color.secondary, "市值": Palette.accent]).ledgerAmountAxis()
            .frame(height: 230)
            .ledgerHover(series.map { ChartHoverItem($0.month, [("本金", $0.cost), ("市值", $0.value)]) })
        }
        Panel("持仓收益变化", subtitle: "元") {
          if series.allSatisfy({ $0.holdingGain == nil }) {
            EmptyCard(title: "等待历史数据", detail: "录入不同月份的持仓金额与收益，即可查看走势。", icon: "chart.bar.xaxis")
              .frame(height: 230)
          } else {
            Chart(series, id: \.month) { p in
              if let profit = p.holdingGain {
                BarMark(x: .value("月份", p.month), y: .value("收益", Double(profit) / 100), width: .fixed(26))
                  .foregroundStyle(Palette.gain(profit))
              }
            }.ledgerAmountAxis().frame(height: 230)
              .ledgerHover(series.map { ChartHoverItem($0.month, [("持仓收益", $0.holdingGain)]) })
          }
        }
      }
      }
      if category == "全部方向" && visibleCategories.count > 1 {
        DetailSection("投资方向分布") { InvestmentMixCharts(store: store, month: selected) }
      }
      if mode == 0 {
        DetailSection("各投资方向 · 月度对比") {
          Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 22) {
            GridRow {
              Text("方向")
              Text("持仓本金")
              Text("本金较上月")
              Text("持仓收益")
              Text("持仓收益较上月")
            }.font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
            ForEach(visibleCategories, id: \.self) { c in
              let current = store.ledger.month(selected, owner: store.owner, category: c)
              let previous = store.ledger.month(
                Day.previousMonth(selected), owner: store.owner, category: c)
              GridRow {
                Text(c).foregroundStyle(Palette.category(c))
                MoneyLabel(value: current.cost)
                MoneyLabel(value: difference(current.cost, previous.cost))
                MoneyLabel(value: current.holdingGain)
                MoneyLabel(value: difference(current.holdingGain, previous.holdingGain))
              }.font(.system(size: 15)).monospacedDigit()
            }
          }
        }
      }
    }
  }
  private var visibleCategories: [String] {
    let values = store.monthlyAssetSnapshot.values
    let assets = store.assets
    return store.ledger.categories.filter { value in
      (category == "全部方向" || category == value) && assets.contains {
        $0.kind == .fund && $0.category == value && values[$0.id] != nil
      }
    }
  }
  private func difference(_ a: Int64?, _ b: Int64?) -> Int64? {
    guard let a, let b else { return nil }
    return a - b
  }
}
