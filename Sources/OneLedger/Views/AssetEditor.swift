import LedgerCore
import SwiftUI

struct AssetEditor: View {
  let store: LedgerStore
  let asset: Asset?
  @Environment(\.dismiss) private var dismiss
  private let owner: UUID
  private let kind: AssetKind
  @State private var account = ""
  @State private var name = ""
  @State private var code = ""
  @State private var category = "待分类"
  @State private var amount = ""
  @State private var cost = ""
  @State private var gain = ""
  @State private var pending = ""
  @State private var date = Date()
  @State private var note = ""
  @State private var issue = ""
  private let isCreditCard: Bool
  @State private var statementDay = 0
  @State private var repaymentDay = 0
  private var dayOptions: [(Int, String)] { [(0, "不填写")] + (1...31).map { ($0, "每月 \($0) 日") } }
  init(store: LedgerStore, kind: AssetKind, asset: Asset? = nil, isCreditCard: Bool = false) {
    self.store = store
    self.asset = asset
    owner = asset?.owner ?? store.owner ?? store.people[0].id
    self.kind = kind
    self.isCreditCard = kind == .debt && (isCreditCard || asset?.creditCardAccount != nil)
    _statementDay = State(initialValue: asset?.creditCardAccount?.statementDay ?? 0)
    _repaymentDay = State(initialValue: asset?.creditCardAccount?.repaymentDay ?? 0)
    _date = State(initialValue: Day.date(store.assetDate) ?? Date())
    if let a = asset {
      _account = State(initialValue: a.account)
      _name = State(initialValue: a.creditCardAccount != nil && a.name == "信用卡" ? "" : a.name)
      _code = State(initialValue: a.code)
      _category = State(initialValue: a.category)
      if let v = store.assetValue(a.id) {
        _date = State(initialValue: Day.date(v.date) ?? Date())
        _amount = State(initialValue: Money.input(v.value))
        _cost = State(initialValue: v.cost.map(Money.input) ?? "")
        _gain = State(initialValue: v.gain.map(Money.input) ?? "")
        _pending = State(initialValue: v.pending.map(Money.input) ?? "")

        _note = State(initialValue: v.userNote)
      }
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        Text(isCreditCard ? (asset == nil ? "新增信用卡" : "更新信用卡") : kind == .debt ? "登记负债余额" : asset == nil ? "新增资产记录" : "更新资产与估值").font(.title2.weight(.semibold))
        Spacer()
        Label(store.name(owner) + " · " + (isCreditCard ? "未分期" : kind.rawValue), systemImage: "book.closed")
          .foregroundStyle(.secondary).lineLimit(1)
      }
      Form {
        HStack(spacing: 14) {
          LedgerInput(isCreditCard ? "银行" : "账户 / 平台", text: $account)
          LedgerInput(isCreditCard ? "卡片名称 / 尾号（可选）" : kind == .debt ? "负债名称" : "资产名称", text: $name)
        }
        HStack(spacing: 14) {
          LedgerDateField(kind == .debt ? "记录日期" : "估值日期", selection: $date, upperBound: Day.date(store.assetDate))
          if kind == .fund {
            LedgerChoice(title: "投资方向", selection: $category, options: Array(Set(store.ledger.categories + [category])).sorted().map { ($0, $0) })
          }
        }
        HStack(alignment: .bottom, spacing: 14) {
          LedgerMoneyInput(kind == .debt ? "未还金额（元）" : "金额（元）", text: $amount, emphasized: true)
          if kind == .fund || kind == .pension {
            LedgerMoneyInput("持仓收益（元）", text: $gain)
          }
        }
        if isCreditCard {
          HStack(spacing: 14) {
            LedgerChoice(title: "出账日（可选）", selection: $statementDay, options: dayOptions)
            LedgerChoice(title: "还款日（可选）", selection: $repaymentDay, options: dayOptions)
          }
        }
        if kind == .fund || kind == .pension {
          HStack {
            Text(cost.isEmpty ? "持仓本金（自动计算）" : "持仓本金（手动）").foregroundStyle(.secondary)
            Spacer()
            MoneyLabel(value: cost.isEmpty ? Money.holdingPrincipal(value: Money.parse(amount) ?? 0, gain: Money.parse(gain)) : Money.parse(cost))
          }
        }
        LedgerInput("备注（可选）", text: $note)
        if kind == .fund || kind == .pension {
          DisclosureGroup(kind == .fund ? "本金与基金代码" : "本金与买入金额") {
            LedgerMoneyInput("手动本金（留空则自动计算）", text: $cost)
            if kind == .fund { LedgerInput("基金代码（可选）", text: $code) }
            else { LedgerMoneyInput("买入中金额（已确认填 0）", text: $pending) }
          }
        }
      }.formStyle(.grouped).scrollContentBackground(.hidden)
          .background(Palette.surface, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
      Text(isCreditCard ? "仅填写未分期欠款。还款日不会自动清零余额。" : "同日登记会更新原金额，其他日期保留。").font(.callout).foregroundStyle(.secondary)
      if !issue.isEmpty { Text(issue).font(.caption).foregroundStyle(.red) }
      HStack {
        Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
        Spacer()
        Button("保存") { save() }.buttonStyle(LedgerButtonStyle(prominent: true)).keyboardShortcut(
          .defaultAction)
      }
    }.padding(24).frame(width: 580, height: kind == .fund || kind == .pension ? 660 : isCreditCard ? 640 : 560).controlSize(.large).buttonStyle(LedgerButtonStyle())
      .background(Palette.canvas)
      .disclosureGroupStyle(LedgerDisclosureStyle())
  }
  private func save() {
    do {
      try store.saveAssetInput(AssetInput(existing: asset?.id, owner: owner, kind: kind,
        account: account, name: name, code: code, category: category, amount: amount,
        cost: cost, gain: gain, pending: pending, date: date.ledgerDay, note: note,
        creditCardAccount: isCreditCard ? CreditCardAccount(statementDay: statementDay == 0 ? nil : statementDay,
          repaymentDay: repaymentDay == 0 ? nil : repaymentDay) : nil), month: store.assetMonth)
      dismiss()
    } catch { issue = error.localizedDescription }
  }
}
