import LedgerCore
import SwiftUI

struct FundHoldingsTable: View {
  let store: LedgerStore
  let assets: [Asset]
  let snapshot: MonthlyValuationIndex
  let grouping: Int
  let detail: (Asset) -> Void
  @State private var expanded: String?
  @State private var sort = HoldingSort.value
  @State private var descending = true
  private var groups: [HoldingSummary] {
    snapshot.holdingSummaries(assets, grouping: HoldingGrouping(rawValue: grouping) ?? .fund).sorted { left, right in
      HoldingSort.precedes(sort.amount(value: left.value, cost: left.cost, gain: left.gain),
        sort.amount(value: right.value, cost: right.cost, gain: right.gain),
        descending: descending, leftName: left.name, rightName: right.name)
    }
  }
  var body: some View {
    let groups = groups
    LazyVStack(spacing: 0) {
      HStack(spacing: 14) {
        Text(grouping == 1 ? "投资方向" : grouping == 2 ? "账户 / 平台" : "基金名称")
          .frame(maxWidth: .infinity, alignment: .leading)
        sortHeader(.value, "持有金额")
        sortHeader(.cost, "持仓本金")
        sortHeader(.gain, "持仓收益")
        Color.clear.frame(width: 14, height: 1)
      }.font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.muted)
        .padding(.horizontal, 16).frame(height: 44).background(Palette.accent.opacity(0.045))
      ForEach(groups) { group in
        Divider()
        Button {
          if grouping == 0, group.assets.count == 1, let asset = group.assets.first { detail(asset) }
          else { expanded = expanded == group.id ? nil : group.id }
        } label: {
          HStack(spacing: 14) {
            HStack(spacing: 10) {
              if grouping == 1 { Circle().fill(Palette.category(group.name)).frame(width: 7, height: 7) }
              VStack(alignment: .leading, spacing: 4) {
                Text(group.name).fontWeight(.medium).lineLimit(2)
                if grouping == 0, group.assets.count == 1, let asset = group.assets.first {
                  Text(asset.account + " · " + asset.category).font(LedgerTypography.context).foregroundStyle(Palette.muted)
                }
              }
              if group.assets.count > 1 { Text("\(group.assets.count)").font(.caption).foregroundStyle(Palette.muted) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            Text(Money.format(group.value)).lineLimit(1).minimumScaleFactor(0.85).font(.system(size: 16, weight: .semibold)).frame(width: 132, alignment: .trailing)
            MoneyLabel(value: group.cost).lineLimit(1).minimumScaleFactor(0.85).frame(width: 132, alignment: .trailing)
            GainLabel(value: group.gain).lineLimit(1).minimumScaleFactor(0.85).frame(width: 132, alignment: .trailing)
            Group {
              if grouping == 0 && group.assets.count == 1 {
                Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.muted)
              } else {
                LedgerChevron(expanded: expanded == group.id)
              }
            }.frame(width: 14)
          }.font(.system(size: 14)).monospacedDigit().padding(.horizontal, 16).padding(.vertical, 8).frame(minHeight: 60)
            .background(expanded == group.id ? Palette.accent.opacity(0.06) : .clear).contentShape(Rectangle())
        }.buttonStyle(LedgerOptionButtonStyle())
          .accessibilityLabel("\(group.name)，持有金额\(Money.format(group.value))，" +
            (grouping == 0 && group.assets.count == 1 ? "查看详情" : expanded == group.id ? "收起持仓" : "展开持仓"))
          .accessibilityValue(grouping == 0 && group.assets.count == 1 ? "" : expanded == group.id ? "已展开" : "已收起")
        if expanded == group.id {
          ForEach(group.assets) { asset in
            if let value = snapshot.values[asset.id] {
              Button { detail(asset) } label: {
              HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                  Text(grouping == 0 ? asset.account : asset.name).lineLimit(2)
                  Text(grouping == 0 ? asset.category : asset.account).font(.caption).foregroundStyle(Palette.muted)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Text(Money.format(value.value)).lineLimit(1).minimumScaleFactor(0.85).fontWeight(.medium).frame(width: 132, alignment: .trailing)
                MoneyLabel(value: value.holdingCost).lineLimit(1).minimumScaleFactor(0.85).frame(width: 132, alignment: .trailing)
                GainLabel(value: value.gain).lineLimit(1).minimumScaleFactor(0.85).frame(width: 132, alignment: .trailing)
                Image(systemName: "arrow.up.right.square").frame(width: 14).foregroundStyle(Palette.muted)
              }.font(.system(size: 14)).monospacedDigit().padding(.leading, 32).padding(.trailing, 16)
                .padding(.vertical, 6).frame(minHeight: 56).background(Palette.accent.opacity(0.045))
                .contentShape(Rectangle())
              }.buttonStyle(LedgerOptionButtonStyle())
                .accessibilityLabel("查看" + asset.name + "在" + asset.account + "的详情")
            }
          }
        }
      }
    }.clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
      .ledgerCard()
      .onChange(of: grouping) { _, _ in expanded = nil }
      .onChange(of: store.assetMonth) { _, _ in expanded = nil }
      .onChange(of: assets.map(\.id)) { _, ids in
        if let expanded, !groups.contains(where: { $0.id == expanded }) { self.expanded = nil }
      }
  }
  private func sortHeader(_ field: HoldingSort, _ title: String) -> some View {
    Button {
      if sort == field { descending.toggle() } else { sort = field; descending = true }
    } label: {
      HStack(spacing: 4) {
        Text(title)
        Image(systemName: sort == field ? (descending ? "arrow.down" : "arrow.up") : "arrow.up.arrow.down")
          .font(.system(size: 9)).opacity(sort == field ? 1 : 0.35)
      }.frame(width: 132, height: 36, alignment: .trailing).contentShape(Rectangle())
    }.buttonStyle(.plain).foregroundStyle(sort == field ? Palette.accent : Palette.muted)
      .accessibilityLabel(title + (sort == field ? (descending ? "，降序" : "，升序") : "，点击降序排列"))
  }
}
