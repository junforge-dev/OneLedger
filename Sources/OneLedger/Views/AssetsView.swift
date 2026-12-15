import AppKit
import LedgerCore
import SwiftUI

struct AssetsView: View {
  let store: LedgerStore
  let kind: AssetKind
  var accountSelection: Binding<AssetKind>? = nil
  var debtSelection: Binding<Int>? = nil
  var creditCardsOnly = false
  var legacyRecordsOnly = false
  @State private var presentation: AssetPresentation?
  @State private var search = ""
  @State private var deleting: Asset?
  @State private var showDelete = false
  @State private var fundGrouping = 0
  @AppStorage("hideSmallFundHoldings") private var hideSmallFunds = true
  @AppStorage("minimumFundHoldingAmount") private var minimumFundAmount = 2000.0
  var body: some View {
    let snapshot = kind == .fund ? store.displaySnapshot(for: kind) : store.monthlyAssetSnapshot
    let carried = snapshot.month != store.assetMonth
    let allRows = store.assets.filter { $0.kind == kind && snapshot.values[$0.id] != nil
      && (kind != .debt || ($0.creditCardAccount != nil) == creditCardsOnly) }
    let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
    let matches: (Asset) -> Bool = {
      query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
        || $0.account.localizedCaseInsensitiveContains(query) || $0.code.localizedCaseInsensitiveContains(query)
    }
    let unrecorded = creditCardsOnly ? store.assets.filter {
      $0.creditCardAccount != nil && snapshot.values[$0.id] == nil
    } : []
    let rows = allRows.filter(matches)
      .sorted { (snapshot.values[$0.id]?.value ?? 0) > (snapshot.values[$1.id]?.value ?? 0) }
    let visible = kind == .fund && hideSmallFunds
      ? snapshot.visibleFundIDs(store.ledger.assets, owner: store.owner, minimum: Money.parse(String(minimumFundAmount)) ?? 200_000) : Set(rows.map(\.id))
    let displayedRows = rows.filter { visible.contains($0.id) }
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 18) {
        HStack {
          PageTitle(
            title: legacyRecordsOnly ? "历史负债余额" : accountSelection != nil ? Page.accounts.rawValue : debtSelection != nil ? "借入与负债" : kind == .fund ? "基金持仓" : kind.rawValue)
          if kind != .cash && !legacyRecordsOnly {
            Button(creditCardsOnly ? "新增信用卡" : "新增记录", systemImage: "plus") { presentation = .editor(kind, nil) }.buttonStyle(LedgerButtonStyle(prominent: true))
          }
        }
        if let accountSelection {
          LedgerSegments(title: "资产类型", selection: accountSelection,
            options: [(.cash, "现金与存款"), (.gold, "黄金"), (.other, "其他资产")]).frame(width: 400)
        }
        if let debtSelection {
          DebtSections(selection: debtSelection)
        }
        if debtSelection != nil || legacyRecordsOnly { AssetMonthBar(store: store) }
        if carried { EstimateBanner(store: store, source: snapshot.month) }
        let values = allRows.compactMap { snapshot.values[$0.id] }
        let knownCost = values.count == allRows.count && values.allSatisfy { $0.holdingCost != nil }
        let knownGain = values.count == allRows.count && values.allSatisfy { $0.gain != nil }
        if allRows.count > 1 || (!allRows.isEmpty && (kind == .fund || kind == .pension)) {
        HStack {
          Metric(title: kind == .debt ? "未还金额" : kind == .fund ? "全部持仓市值" : "总额", value: Money.format(values.reduce(0, { $0 + $1.value })))
          if kind == .fund || kind == .pension {
          Metric(
            title: "持仓本金",
            value: knownCost && !values.isEmpty
              ? Money.format(values.reduce(0, { $0 + ($1.holdingCost ?? 0) })) : "待补充", emphasized: false)
          Metric(
            title: "持仓收益",
            value: knownGain && !values.isEmpty
              ? Money.format(values.reduce(0, { $0 + ($1.gain ?? 0) })) : "待补充", emphasized: false)
          }
        }
        }
        if kind != .cash && (allRows.count + unrecorded.count > 1 || !search.isEmpty || (kind == .fund && !allRows.isEmpty)) {
        HStack(spacing: 14) {
          if allRows.count + unrecorded.count > 1 || !search.isEmpty {
          LedgerSearchField(text: $search, placeholder: kind == .fund ? "名称、代码或平台" : "名称或账户")
            .frame(minWidth: 140, maxWidth: 320)
          }
          Spacer(minLength: 0)
          if kind == .fund {
            FundFilterControl(enabled: $hideSmallFunds, minimum: $minimumFundAmount)
            LedgerSegments(title: "持仓分组", selection: $fundGrouping,
              options: [(0, "按基金"), (1, "按方向"), (2, "按账户")]).frame(width: 240)
          }
        }
        }
        if kind == .cash {
          if allRows.isEmpty { CarriedAssetBalances(store: store, kind: kind) { EmptyView() } }
          CashBalancesView(store: store).id(store.assetMonth)
        } else if rows.isEmpty && !query.isEmpty && !unrecorded.contains(where: matches) {
          EmptyCard(title: "没有匹配的记录", detail: "换一个名称或平台，或清除搜索查看全部。", icon: "magnifyingglass")
        } else if rows.isEmpty && unrecorded.isEmpty {
          CarriedAssetBalances(store: store, kind: kind) {
            EmptyCard(
            title: "该月份暂无记录",
            detail: creditCardsOnly ? "登记本月未分期欠款，出账日和还款日可选填。" : kind == .debt ? "登记本月未还余额与记录日期。" : kind == .fund ? "在本月截图中导入持仓，或手动添加记录。" : "录入余额、本金和估值日期；未知本金可以留空。")
          }
        }
        if creditCardsOnly {
          ForEach(unrecorded.filter(matches)) { card in
            HStack {
              VStack(alignment: .leading, spacing: 5) {
                Text(card.account + " · " + card.name).font(LedgerTypography.name)
                Text(store.assetMonth + " 未登记").font(LedgerTypography.context).foregroundStyle(.secondary)
              }
              Spacer()
              Button("登记余额") { presentation = .editor(.debt, card) }.buttonStyle(LedgerButtonStyle())
            }.padding(20).background(.background, in: RoundedRectangle(cornerRadius: 14))
          }
        }
        if kind == .fund && !rows.isEmpty && displayedRows.isEmpty {
          EmptyCard(title: "当前持仓均低于筛选金额", detail: "取消隐藏即可查看全部持仓。")
        }
        if kind == .fund && !displayedRows.isEmpty {
          if displayedRows.count != allRows.count {
            HStack {
              Text("筛选结果 · \(displayedRows.count) 项").foregroundStyle(.secondary)
              Spacer()
              Text(Money.format(displayedRows.reduce(0) { $0 + (snapshot.values[$1.id]?.value ?? 0) }))
                .font(LedgerTypography.name).monospacedDigit()
            }
          }
          FundHoldingsTable(store: store, assets: displayedRows, snapshot: snapshot, grouping: fundGrouping,
            detail: { presentation = .detail($0) })
        } else if kind != .fund && kind != .cash {
          ForEach(rows) { a in
            AssetRow(
              store: store, asset: a, edit: { presentation = .editor(a.kind, a) },
              remove: {
                deleting = a
                showDelete = true
              })
          }
        }
      }.padding(24)
    }.sheet(item: $presentation) { destination in
      switch destination {
      case .editor(let kind, let asset): AssetEditor(store: store, kind: kind, asset: asset, isCreditCard: creditCardsOnly)
      case .detail(let asset): HoldingDetailView(store: store, asset: asset, estimate: carried ? snapshot.values[asset.id] : nil,
        edit: { presentation = .editor(asset.kind, asset) },
        remove: { presentation = nil; deleting = asset; showDelete = true })
      }
    }.onChange(of: store.assetMonth) { _, _ in search = ""; presentation = nil; showDelete = false }
    .confirmationDialog("删除该资产的 " + store.assetMonth + " 记录？", isPresented: $showDelete, titleVisibility: .visible) {
      Button("删除本月记录", role: .destructive) {
        guard let a = deleting else { return }
        do { try store.removeMonthlyAsset(a.id, month: store.assetMonth) }
        catch { store.error = error.localizedDescription }
      }
      Button("取消", role: .cancel) {}
    } message: { Text("其他月份的估值和原图保留。") }
  }
}
struct AccountsView: View {
  let store: LedgerStore
  @Binding var kind: AssetKind
  var body: some View {
    AssetsView(store: store, kind: kind, accountSelection: $kind).id(kind)
  }
}
