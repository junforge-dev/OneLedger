import LedgerCore
import SwiftUI

/// Record principal returns on callable loans independently of monthly interest.
struct PrincipalRepaymentEditor: View {
  let store: LedgerStore
  let loan: Loan
  @Environment(\.dismiss) private var dismiss
  @State private var date = Date()
  @State private var amount = ""
  @State private var error = ""

  var body: some View {
    let current = store.loans.first { $0.id == loan.id } ?? loan
    let remaining = store.loanSnapshot(current).balance.principal
    VStack(alignment: .leading, spacing: 20) {
      Text(loan.person + " · 登记还本").font(.title2.weight(.semibold))
      LabeledContent("当前剩余本金", value: Money.format(remaining)).font(.title3).monospacedDigit()
      LedgerDateField("还本日期", selection: $date, upperBound: Date())
      HStack(alignment: .bottom) {
        LedgerMoneyInput("归还本金（元）", text: $amount, emphasized: true)
        Button("全部还本") { amount = Money.input(remaining) }
      }
      Text("现金余额需单独更新。")
        .font(.callout).foregroundStyle(.secondary)
      if !error.isEmpty { Text(error).foregroundStyle(.red) }
      HStack {
        Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
        Spacer()
        Button("保存还本") {
          guard let value = Money.parse(amount), value > 0 else { error = "请输入有效的还本金额"; return }
          do {
            try store.performUpdate { ledger in
              guard let index = ledger.loans.firstIndex(where: { $0.id == loan.id }) else {
                throw LedgerError.invalid("借贷记录已不存在")
              }
              try ledger.loans[index].recordPrincipalRepayment(value, on: date.ledgerDay)
            }
            dismiss()
          } catch { self.error = error.localizedDescription }
        }.buttonStyle(LedgerButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
      }
    }.padding(24).frame(width: 520).buttonStyle(LedgerButtonStyle())
  }
}
