import LedgerCore
import SwiftUI

struct CashBalancesView: View {
  let store: LedgerStore
  @State private var entries: [CashBalanceEntry] = []
  @State private var date = Date()
  @State private var issue = ""
  @State private var saved = ""
  @State private var originalBalances: [CashBalanceEntry] = []
  @State private var expandedHistory: Set<UUID> = []
  @State private var deleting: UUID?
  @State private var confirmsDelete = false
  private var filledCount: Int { entries.filter { !$0.isEmpty }.count }
  var body: some View {
    let historyByAsset = Dictionary(grouping: store.ledger.valuations, by: \.asset)
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text("现金余额录入").font(.headline)
        Spacer()
        if !saved.isEmpty {
          Label(saved, systemImage: "checkmark.circle").font(.callout).foregroundStyle(LedgerTheme.jade.color)
        }
        LedgerDateField("余额日期", selection: $date, upperBound: Day.date(store.assetDate), showsLabel: false).frame(width: 200)
        Button("保存余额") { save() }.buttonStyle(LedgerButtonStyle(prominent: true))
          .disabled(filledCount == 0).keyboardShortcut("s", modifiers: .command)
      }
      if !issue.isEmpty { Text(issue).font(.callout).foregroundStyle(.red) }
      VStack(spacing: 12) {
        HStack(spacing: 12) {
          Text("银行 / 账户").frame(maxWidth: .infinity, alignment: .leading)
          Text("账户名称（可选）").frame(maxWidth: .infinity, alignment: .leading)
          Text("余额（元）").frame(width: 140, alignment: .leading)
          Text("备注（可选）").frame(maxWidth: .infinity, alignment: .leading)
          Color.clear.frame(width: 44, height: 1)
        }.font(LedgerTypography.context).foregroundStyle(.secondary)
        ForEach(entries) { snapshot in
          let entryBinding = $entries.identifiedElement(snapshot)
          let entry = entryBinding.wrappedValue
          VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 12) {
              TextField("银行名称", text: entryBinding.account).frame(maxWidth: .infinity)
                .accessibilityLabel("第 \(rowNumber(entry.id)) 行银行 / 账户")
              TextField("账户名称", text: entryBinding.name).frame(maxWidth: .infinity)
                .accessibilityLabel("第 \(rowNumber(entry.id)) 行账户名称")
              VStack(alignment: .trailing, spacing: 4) {
                LedgerMoneyTextField("0.00", text: entryBinding.amount)
                  .textFieldStyle(LedgerTextFieldStyle(emphasized: true))
                  .accessibilityLabel("第 \(rowNumber(entry.id)) 行余额")
                WanAmountLabel(text: entry.amount)
              }.frame(width: 140)
              TextField("备注", text: entryBinding.note).frame(maxWidth: .infinity)
                .accessibilityLabel("第 \(rowNumber(entry.id)) 行备注")
              rowMenu(entry)
            }
            if let lastDate = entry.lastDate {
              let history = entry.assetID.flatMap { historyByAsset[$0] } ?? []
              if history.count > 1 {
                DisclosureGroup(isExpanded: Binding(get: { expandedHistory.contains(entry.id) }, set: { value in
                  if value { expandedHistory.insert(entry.id) } else { expandedHistory.remove(entry.id) }
                })) {
                  ForEach(history.sorted { $0.date > $1.date }) { value in
                    HStack {
                      Text(value.date)
                      Spacer()
                      Text(Money.format(value.value)).monospacedDigit()
                      if !value.userNote.isEmpty { Text(value.userNote).foregroundStyle(.secondary) }
                    }.font(.callout).padding(.vertical, 4)
                  }
                } label: { Text("最近记录 \(lastDate) · 历史余额").font(LedgerTypography.context).foregroundStyle(.secondary) }
              } else {
                Text("最近记录 \(lastDate)").font(LedgerTypography.context).foregroundStyle(.secondary)
              }
            }
          }
        }
      }
      Button("添加一行", systemImage: "plus") { entries.append(CashBalanceEntry()); saved = "" }
    }.padding(18).ledgerCard()
      .onChange(of: entries.filter { !$0.isEmpty }) { _, value in
        if value != originalBalances { saved = ""; issue = "" }
      }
      .onChange(of: date) { _, _ in saved = ""; issue = "" }
      .textFieldStyle(LedgerTextFieldStyle())
      .onAppear { date = Day.date(store.assetDate) ?? Date(); reload() }
      .onChange(of: store.ledger.valuations) { _, _ in
        if storedBalances != originalBalances { reload() }
      }
      .confirmationDialog("删除该账户的 " + store.assetMonth + " 余额？", isPresented: $confirmsDelete, titleVisibility: .visible) {
        Button("删除", role: .destructive) {
          guard let id = deleting else { return }
          do { try store.removeMonthlyAsset(id, month: store.assetMonth) }
          catch { store.error = error.localizedDescription }
          if store.assetValue(id) == nil {
            originalBalances.removeAll { $0.assetID == id }
            entries.removeAll { $0.assetID == id }; expandedHistory.remove(id); saved = ""
          }
        }
        Button("取消", role: .cancel) {}
      } message: { Text("其他月份的余额和资金流水保留。") }
  }
  private func rowNumber(_ id: UUID) -> Int { (entries.firstIndex { $0.id == id } ?? 0) + 1 }
  private func rowMenu(_ entry: CashBalanceEntry) -> some View {
    RecordActions(label: "第 \(rowNumber(entry.id)) 行的更多操作", actions: [
      RecordAction(title: entry.assetID == nil ? "移除此行" : "删除本月余额", icon: "trash", destructive: true) {
        if let id = entry.assetID { deleting = id; confirmsDelete = true }
        else { entries.removeAll { $0.id == entry.id }; saved = "" }
      }
    ]).frame(width: 44)
  }
  private var storedBalances: [CashBalanceEntry] {
    store.assets.filter { $0.kind == .cash && store.assetValue($0.id) != nil }.sorted { ($0.account, $0.name) < ($1.account, $1.name) }
      .map { CashBalanceEntry(asset: $0, valuation: store.assetValue($0.id)) }
  }
  private func reload() {
    originalBalances = storedBalances
    entries = originalBalances + (0..<3).map { _ in CashBalanceEntry() }
    saved = ""; issue = ""
  }
  private func save() {
    issue = ""; saved = ""
    do {
      guard let owner = store.owner else { throw LedgerError.invalid("请选择要录入的账本") }
      guard date.ledgerDay.hasPrefix(store.assetMonth + "-") else {
        throw LedgerError.invalid("请选择 " + store.assetMonth + " 内的余额日期")
      }
      let count = try store.saveCashBalances(entries, date: date.ledgerDay, owner: owner)
      reload()
      saved = "已保存 \(count) 个账户"
    } catch { issue = error.localizedDescription }
  }
}
