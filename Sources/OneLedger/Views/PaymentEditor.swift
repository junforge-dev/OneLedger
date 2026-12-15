import LedgerCore
import SwiftUI

/// New payments are for dated one-off contracts. Existing payments retain their
/// original installment and can still be corrected for any repayment method.
struct PaymentEditor: View {
  let store: LedgerStore
  let loan: Loan
  let payment: Payment?
  @Environment(\.dismiss) private var dismiss
  @State private var partial = false
  @State private var number: Int
  @State private var date: Date
  @State private var principal: String
  @State private var interest: String
  @State private var error = ""

  init(store: LedgerStore, loan: Loan, payment: Payment? = nil) {
    self.store = store
    self.loan = loan
    self.payment = payment
    _number = State(initialValue: payment?.installment ?? 1)
    _date = State(initialValue: Day.date(payment?.date ?? store.currentDay) ?? Date())
    _principal = State(initialValue: payment.map { Money.input($0.principal) } ?? "")
    _interest = State(initialValue: Money.input(payment?.interest ?? 0))
  }

  private var actionName: String { loan.direction == .lent ? "收款" : "还款" }
  private var full: Bool { payment == nil && !partial }
  private var title: String {
    let action = payment != nil ? "编辑" : (date.ledgerDay < loan.firstDue ? "提前" : "登记")
    return loan.person + " · " + action + actionName
  }

  var body: some View {
    let snapshot = store.loanSnapshot(loan)
    let quote = payment == nil ? try? loan.datedPayoff(on: date.ledgerDay, today: store.currentDay) : nil
    let p = full ? quote?.principal : Money.parse(principal)
    let i = full ? quote?.interest : Money.parse(interest)
    VStack(alignment: .leading, spacing: 16) {
      Text(title).font(.title2.weight(.semibold)).lineLimit(2)
      if payment == nil {
        HStack {
          Text("约定还款日 " + loan.firstDue)
          Spacer()
          Text("剩余本金 " + Money.format(snapshot.balance.principal))
        }.foregroundStyle(Palette.muted).monospacedDigit()
        LedgerSegments(title: "归还方式", selection: $partial, options: [(false, "全部结清"), (true, "部分归还")])
          .onChange(of: partial) { _, _ in error = "" }
      } else if loan.method != .lumpSum {
        installmentPicker(snapshot)
      }
      LedgerDateField(actionName + "日期", selection: $date, upperBound: Day.date(store.currentDay))
        .onChange(of: date) { _, _ in error = "" }
      if full {
        HStack {
          Text("本金 " + (p.map(Money.format) ?? "—"))
          Spacer()
          Text("利息 " + (i.map(Money.format) ?? "—"))
        }.monospacedDigit()
      } else {
        HStack(spacing: 16) {
          LedgerMoneyInput("实际本金（元）", text: $principal, emphasized: true)
            .disabled(loan.hasMonthlyOnDemandInterest && number != 0)
          LedgerMoneyInput(loan.creditCard == nil ? "实际利息（元）" : "实际手续费（元）", text: $interest, emphasized: true)
            .disabled(loan.hasMonthlyOnDemandInterest && number == 0)
        }
      }
      if payment == nil {
        if quote == nil {
          Text("日期须在起息日至今天之间，且不能早于上次登记。").foregroundStyle(.red)
        } else if let agreed = loan.agreedInterest, agreed > 0 {
          Text("约定总利息 " + Money.format(agreed) + "，提前归还不变。").foregroundStyle(Palette.muted)
        } else if loan.annualRate > 0 {
          Text("按剩余本金逐日计息，最晚计至约定还款日。").foregroundStyle(Palette.muted)
        }
      }
      Divider()
      HStack {
        Text("本次" + actionName).font(.headline)
        Spacer()
        if let p, let i, p >= 0, i >= 0 {
          WanAmountLabel(text: Money.input(p + i))
          Text(Money.format(p + i)).font(LedgerTypography.groupAmount).monospacedDigit()
        } else {
          Text("—").foregroundStyle(.secondary)
        }
      }
      if !error.isEmpty { Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
      HStack {
        Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
        Spacer()
        Button(payment == nil ? "保存" + actionName : "保存修改") {
          save(principal: p, interest: i, quote: quote)
        }.buttonStyle(LedgerButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
          .disabled(payment == nil && quote == nil)
      }
    }.padding(24).frame(width: 540).controlSize(.large).buttonStyle(LedgerButtonStyle())
      .background(Palette.surface)
  }

  @ViewBuilder private func installmentPicker(_ snapshot: LoanSnapshot) -> some View {
    let planned = LoanPaymentOptions.rows(snapshot: snapshot, editing: true)
    if planned.count > 1 {
      Picker("对应期数", selection: $number) {
        ForEach(planned) { row in
          Text(row.number == 0 ? "归还本金" : "第 \(row.number) 期 · " + row.date).tag(row.number)
        }
      }
    } else if let row = planned.first {
      LabeledContent("对应期数", value: row.number == 0 ? "归还本金" : "第 \(row.number) 期 · " + row.date)
    }
  }

  private func save(principal p: Int64?, interest i: Int64?, quote: Payment?) {
    guard let p, let i, p >= 0, i >= 0, p > 0 || i > 0 else {
      error = "请填写非负金额（最多两位小数），本金与利息不能同时为零"
      return
    }
    guard date.ledgerDay >= loan.start, date.ledgerDay <= store.currentDay else {
      error = "实际日期须在起息日和今天之间"
      return
    }
    do {
      try store.performUpdate { ledger in
        guard let index = ledger.loans.firstIndex(where: { $0.id == loan.id }), ledger.loans[index] == loan else {
          throw LedgerError.invalid("借款已更新，请重新打开详情")
        }
        var entry = Payment(installment: number, date: date.ledgerDay, principal: p, interest: i)
        if let payment {
          entry.id = payment.id
          try ledger.loans[index].replacePayment(entry)
        } else {
          if partial && quote?.principal == p && quote?.interest == i {
            throw LedgerError.invalid("本次金额已覆盖全部本息，请选择全部结清")
          }
          try ledger.loans[index].recordDatedPayment(entry, today: store.currentDay)
        }
      }
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}
