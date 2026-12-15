import LedgerCore
import SwiftUI

struct PensionView: View {
  let store: LedgerStore
  @State private var adding = false
  @State private var editing: Asset?
  @State private var deleting: Asset?
  @State private var confirmsDelete = false
  @State private var selected: UUID?
  private var accounts: [Asset] { store.assets.filter { $0.kind == .pension && store.assetValue($0.id) != nil } }
  private var history: [PensionHistoryPoint] { store.ledger.pensionHistory(owner: store.owner, asset: selected, on: store.assetDate) }
  var body: some View {
    let accounts = accounts
    let visibleAccounts = accounts.filter { selected == nil || $0.id == selected }
    let history = history
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 18) {
        HStack {
          PageTitle(title: "个人养老金")
          Button("添加账户", systemImage: "plus") { adding = true }.buttonStyle(LedgerButtonStyle(prominent: true))
        }
        if accounts.count > 1 {
          LedgerChoice(title: "养老金账户", selection: $selected,
            options: [(nil, "全部账户")] + accounts.map { (Optional($0.id), $0.account + " · " + $0.name) }).frame(width: 340)
        }
        if !accounts.isEmpty {
        HStack {
          Metric(title: "总金额", value: Money.format(history.first { $0.month == store.assetMonth }?.value ?? 0))
          Metric(title: "本金", value: history.first { $0.month == store.assetMonth }?.cost.map(Money.format) ?? "待补充", emphasized: false)
          Metric(title: "持仓收益", value: history.first { $0.month == store.assetMonth }?.gain.map(Money.format) ?? "待补充", emphasized: false)
        }
        }
        ForEach(visibleAccounts) { account in
          HStack {
            Label(account.account + " · " + account.name, systemImage: "building.columns").font(.headline)
            Spacer()
            if visibleAccounts.count > 1, let value = store.assetValue(account.id) {
              Text(Money.format(value.value)).font(LedgerTypography.groupAmount).monospacedDigit()
            }
            RecordActions(label: account.name + "的更多操作", actions: [
              RecordAction(title: "编辑信息", icon: "pencil", action: { editing = account }),
              RecordAction(title: "删除本月记录", icon: "trash", destructive: true,
                action: { deleting = account; confirmsDelete = true })
            ])
          }
          let latest = store.assetValue(account.id)
          let detail = (store.ledger.pensionSnapshots ?? []).filter { $0.asset == account.id && $0.date.hasPrefix(store.assetMonth + "-") && $0.date <= store.assetDate }.max { $0.date < $1.date }
          if let detail {
            Panel("理财持仓", subtitle: detail.date) {
              if detail.date != latest?.date || detail.total != latest?.value || detail.gain != latest?.gain {
                Label("账户金额已更新，以下持仓仍为 " + detail.date + " 的记录。", systemImage: "info.circle")
                  .foregroundStyle(.orange).font(.caption)
              }
              HStack {
                Text("产品").frame(maxWidth: .infinity, alignment: .leading)
                Text("持仓金额").frame(width: 120, alignment: .trailing)
                Text("本金").frame(width: 120, alignment: .trailing)
                Text("持仓收益").frame(width: 120, alignment: .trailing)
              }.font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
              ForEach(detail.holdings) { holding in
                HStack(spacing: 8) {
                  Text(holding.name).frame(maxWidth: .infinity, alignment: .leading)
                  MoneyLabel(value: holding.value).fontWeight(.semibold).frame(width: 120, alignment: .trailing)
                  MoneyLabel(value: holding.holdingCost).frame(width: 120, alignment: .trailing)
                  Text(holding.gain.map(Money.format) ?? "待补充")
                    .foregroundStyle(Palette.gain(holding.gain))
                    .monospacedDigit().frame(width: 120, alignment: .trailing)
                }.font(.system(size: 15)).padding(.vertical, 12)
              }
              if detail.cash > 0 {
                HStack { Text("账户现金"); Spacer(); Text(Money.format(detail.cash)) }.foregroundStyle(.secondary)
              }
              if !detail.complete {
                Label("待补充持仓 " + Money.format(detail.total - detail.cash - detail.holdings.reduce(0) { $0 + $1.value }), systemImage: "info.circle")
                  .font(.caption).foregroundStyle(.orange)
              }
            }
          } else {
            if let latest {
              Text("估值 " + latest.date).font(LedgerTypography.context).foregroundStyle(.secondary)
            }
          }
        }
        if accounts.isEmpty {
          CarriedAssetBalances(store: store, kind: .pension) {
            EmptyCard(title: "该月份尚未登记养老金", detail: "导入持仓截图，或录入账户金额和持仓收益。", icon: "leaf")
          }
        }
        if !history.isEmpty { PensionHistoryView(points: history, endingMonth: store.assetMonth).id("\(selected?.uuidString ?? "")|\(store.assetMonth)") }
      }.padding(24)
    }.sheet(isPresented: $adding) { AssetEditor(store: store, kind: .pension) }
      .onChange(of: store.assetMonth) { _, _ in selected = nil }
      .sheet(item: $editing) { AssetEditor(store: store, kind: .pension, asset: $0) }
      .confirmationDialog("删除该养老金账户的 " + store.assetMonth + " 记录？", isPresented: $confirmsDelete, titleVisibility: .visible) {
        Button("删除本月记录", role: .destructive) {
          guard let deleting else { return }
          do { try store.removeMonthlyAsset(deleting.id, month: store.assetMonth); selected = nil }
          catch { store.error = error.localizedDescription }
        }
        Button("取消", role: .cancel) {}
      } message: { Text("其他月份的账户金额、产品明细和原图保留。") }
  }
}
