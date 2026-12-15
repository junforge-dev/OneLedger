import LedgerCore
import SwiftUI

struct FlowEditor: View {
  let store: LedgerStore
  let asset: Asset
  @Environment(\.dismiss) private var dismiss
  @State private var kind: FlowKind = .buy
  @State private var date = Date()
  @State private var amount = ""
  @State private var error = ""
  @State private var deleting: InvestmentFlow?
  @State private var confirmsDelete = false
  var month: String { String(date.ledgerDay.prefix(7)) }
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text(asset.name).font(.title2)
      Text("资金流水").font(.headline)
      VStack(spacing: 12) {
        LedgerChoice(title: "类型", selection: $kind, options: FlowKind.allCases.map { ($0, $0.rawValue) })
        HStack(alignment: .top, spacing: 16) {
          LedgerDateField("日期 / 核对月份", selection: $date, upperBound: Date())
          LedgerMoneyInput("实际现金金额（元）", text: $amount)
        }
      }
      Text("申购填实际支出，赎回填实际到账，现金分红单列。已包含在交易金额中的费用勿重复录入。流水用于收益核算，不自动修改最新估值。").font(.caption)
        .foregroundStyle(.secondary)
      HStack {
        Button("记录流水") {
          guard let cents = Money.parse(amount), cents > 0 else {
            error = "请填写有效的正金额"
            return
          }
          if change({
            $0.flows.append(
              InvestmentFlow(asset: asset.id, date: date.ledgerDay, kind: kind, amount: cents))
            $0.confirmations.removeAll { $0.asset == asset.id && $0.month == month }
          }) {
            amount = ""
            error = ""
          }
        }.buttonStyle(LedgerButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
        Button("确认 \(month) 流水已完整") {
          _ = change { l in
            l.confirmations.removeAll { $0.asset == asset.id && $0.month == month }
            l.confirmations.append(MonthConfirmation(asset: asset.id, month: month))
          }
        }
      }
      Text(
        store.ledger.confirmations.contains { $0.asset == asset.id && $0.month == month }
          ? "此月已确认（无交易也可确认）" : "此月尚未确认完整"
      ).font(.caption).foregroundStyle(.secondary)
      ScrollView {
        VStack {
          ForEach(store.ledger.flows.filter { $0.asset == asset.id }.sorted { $0.date > $1.date }) {
            flow in
            HStack {
              Text(flow.date)
              Text(flow.kind.rawValue)
              Spacer()
              Text(Money.format(flow.amount))
              Button("删除", role: .destructive) { deleting = flow; confirmsDelete = true }
                .buttonStyle(LedgerButtonStyle())
            }
          }
        }
      }
      if !error.isEmpty { Text(error).foregroundStyle(.red) }
      HStack {
        Spacer()
        Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
      }
    }.padding(24).frame(width: 650, height: 620).controlSize(.large).buttonStyle(
      LedgerButtonStyle())
      .confirmationDialog("删除这笔资金流水？", isPresented: $confirmsDelete, titleVisibility: .visible) {
        Button("删除流水", role: .destructive) {
          guard let flow = deleting else { return }
          _ = change { ledger in
            ledger.flows.removeAll { $0.id == flow.id }
            ledger.confirmations.removeAll { $0.asset == asset.id && $0.month == String(flow.date.prefix(7)) }
          }
        }
        Button("取消", role: .cancel) {}
      }
  }
  private func change(_ change: (inout Ledger) throws -> Void) -> Bool {
    do { try store.performUpdate(change); error = ""; return true }
    catch { self.error = error.localizedDescription; return false }
  }
}
