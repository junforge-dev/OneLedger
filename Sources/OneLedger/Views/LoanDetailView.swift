import LedgerCore
import SwiftUI

struct LoanDetailView: View {
  let store: LedgerStore
  let original: Loan
  @Environment(\.dismiss) private var dismiss
  @State private var editingPayment: Payment?
  @State private var editingLoan = false
  @State private var repayingPrincipal = false
  @State private var repayingDated = false
  @State private var deleting = false
  @State private var archiving = false
  private var loan: Loan { store.loans.first { $0.id == original.id } ?? original }
  private var borrowed: Bool { loan.direction == .borrowed }
  var body: some View {
    let snapshot = store.loanSnapshot(loan)
    let currentID = loan.isArchived ? nil : snapshot.pending.first { !$0.unscheduled }?.id
    let schedule = snapshot.schedule
    VStack(spacing: 0) {
      HStack {
        VStack(alignment: .leading, spacing: 6) {
          Text(loan.person + " · " + loan.direction.rawValue + "详情").font(.title2.weight(.semibold))
          if !loan.borrowingTitle.isEmpty { Text(loan.borrowingTitle).font(.headline) }
          Text("原本金 " + Money.format(loan.principal) + " · " + (loan.creditCard == nil ? loan.repaymentDescription : "信用卡分期"))
            .font(.callout).foregroundStyle(.secondary)
        }
        Spacer()
        if !loan.isArchived && loan.isOnDemand && snapshot.balance.principal > 0 && loan.start <= store.currentDay {
          Button("登记还本") { repayingPrincipal = true }.buttonStyle(LedgerButtonStyle(prominent: true))
        }
        if loan.isDatedSingle && !loan.isArchived && !snapshot.closed && loan.start <= snapshot.date {
          Button((snapshot.date < loan.firstDue ? "提前" : "登记") + (borrowed ? "还款" : "收款")) {
            repayingDated = true
          }.buttonStyle(LedgerButtonStyle(prominent: true))
        }
        if !loan.isArchived { Button("编辑信息") { editingLoan = true } }
        Button(loan.isArchived ? "恢复记录" : "归档记录") {
          if loan.isArchived { setArchived(false) } else { archiving = true }
        }
        Button("删除记录", role: .destructive) { deleting = true }.foregroundStyle(.red)
        Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
      }.padding(20)
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          if let archivedOn = loan.archivedOn {
            Label("已归档 · " + archivedOn + " · 不计入统计", systemImage: "archivebox").font(.headline)
            Text("以下金额截至归档日").font(.callout).foregroundStyle(.secondary)
          }
          LoanRemainingPrincipal(snapshot: snapshot)
          if let monthly = loan.fixedMonthlyInterest {
            Text("每月固定利息 " + Money.format(monthly) + " · 不足月按天折算").font(.callout).foregroundStyle(.secondary)
          }
          if let rates = loan.stagedInterestDescription, let transition = loan.firstAmortizingDate {
            Text(rates).font(.callout)
            Text("首期还本息 · " + transition).font(.callout.weight(.semibold)).foregroundStyle(Palette.accent)
          }
          if !loan.isArchived { LoanTimelineView(loan: loan, snapshot: snapshot) }
          LoanPaidSummary(snapshot: snapshot)
          LoanNoteHighlight(note: loan.note).textSelection(.enabled)
          if let hashes = loan.attachmentSources, !hashes.isEmpty { LoanAttachmentStrip(store: store, hashes: hashes) }
          if loan.isDatedSingle && !loan.payments.isEmpty && !loan.isArchived {
            singleBalance(snapshot)
          } else {
            Text(loan.isArchived ? "原还款计划" : borrowed ? "应还款计划" : "应收款计划").font(.headline)
            LazyVStack(spacing: 0) {
              HStack(spacing: 16) {
                Text("期数").frame(width: 36, alignment: .leading)
                Text("约定日期").frame(width: 110, alignment: .leading)
                Text("本金").frame(maxWidth: .infinity, alignment: .trailing)
                Text(loan.creditCard == nil ? "利息" : "手续费").frame(maxWidth: .infinity, alignment: .trailing)
                Text("合计").frame(maxWidth: .infinity, alignment: .trailing)
              }.font(LedgerTypography.context).foregroundStyle(.secondary).padding(.bottom, 10)
              ForEach(schedule) { row in
                if let phase = loan.introductoryInterest, row.number == 1 || row.number == phase.months + 1 {
                  Text(row.number == 1 ? "前段 · 只收利息" : "后段 · " + loan.method.rawValue)
                    .font(.callout.weight(.semibold)).foregroundStyle(Palette.accent)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
                }
                HStack(spacing: 16) {
                  Text(row.number == 0 ? "本金" : "\(row.number)").frame(width: 36, alignment: .leading)
                  Text(loan.isOnDemand && (!loan.hasMonthlyOnDemandInterest || row.number == 0) ? "随时归还" : (loan.isDatedSingle ? loan.firstDue : loan.dueDate(for: row)))
                    .frame(width: 110, alignment: .leading)
                  Text(Money.format(row.principal)).frame(maxWidth: .infinity, alignment: .trailing)
                  Text(Money.format(row.interest)).frame(maxWidth: .infinity, alignment: .trailing)
                  Text(Money.format(row.total)).fontWeight(row.number == currentID ? .semibold : .regular)
                    .foregroundStyle(row.number == currentID ? Palette.accent : .primary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }.padding(.vertical, 10)
                  .background(row.number == currentID ? Palette.accent.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 6))
                if row.id != schedule.last?.id { Divider().opacity(0.45) }
              }
            }.font(.body).monospacedDigit()
          }
          if !loan.payments.isEmpty {
            Divider()
            Text(borrowed ? "实际还款记录" : "实际收款记录").font(.headline)
            ForEach(loan.payments.sorted { $0.date > $1.date }) { payment in
              HStack {
                Text(payment.date)
                if loan.isDatedSingle {
                  Text(payment.date < loan.firstDue ? "提前归还" : "归还")
                } else {
                  Text(payment.installment == 0 ? "归还本金" : "第 \(payment.installment) 期")
                }
                Text("本金 " + Money.format(payment.principal))
                Text((loan.creditCard == nil ? "利息 " : "手续费 ") + Money.format(payment.interest))
                Spacer()
                if !loan.isArchived { Button("编辑") { editingPayment = payment } }
              }.font(.callout).monospacedDigit()
            }
          }
        }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
      }
    }.frame(minWidth: 820, idealWidth: 940, minHeight: 560, idealHeight: 700)
      .buttonStyle(LedgerButtonStyle())
      .sheet(isPresented: $editingLoan) { LoanEditor(store: store, direction: loan.direction, loan: loan) }
      .sheet(isPresented: $repayingDated) { PaymentEditor(store: store, loan: loan) }
      .sheet(isPresented: $repayingPrincipal) { PrincipalRepaymentEditor(store: store, loan: loan) }
      .confirmationDialog("归档这笔借贷？", isPresented: $archiving, titleVisibility: .visible) {
        Button("归档记录") { setArchived(true) }
        Button("取消", role: .cancel) {}
      } message: { Text("保留历史，不再计入资产、欠款和收付计划。可随时恢复。") }
      .confirmationDialog("删除这笔借贷与收付款历史？", isPresented: $deleting, titleVisibility: .visible) {
        Button("删除记录", role: .destructive) {
          if store.update({ $0.loans.removeAll { $0.id == loan.id } }) { dismiss() }
        }
        Button("取消", role: .cancel) {}
      }
      .sheet(item: $editingPayment) { PaymentEditor(store: store, loan: loan, payment: $0) }
  }
  private func singleBalance(_ snapshot: LoanSnapshot) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      LabeledContent("原约定还款日", value: loan.firstDue).foregroundStyle(.secondary)
      if let left = snapshot.current {
        HStack {
          Text(borrowed ? "剩余应还" : "剩余应收").font(.headline)
          Spacer()
          Text("本金 " + Money.format(left.principal))
          Text("利息 " + Money.format(left.interest))
          Text(Money.format(left.total)).font(.headline).foregroundStyle(Palette.accent)
        }
      }
    }.monospacedDigit()
  }

  private func setArchived(_ archived: Bool) {
    store.update { ledger in
      guard let index = ledger.loans.firstIndex(where: { $0.id == loan.id }) else { return }
      ledger.loans[index].archivedOn = archived ? store.currentDay : nil
    }
  }
}
