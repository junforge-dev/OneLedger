import LedgerCore
import SwiftUI

struct LoanRecordView: View {
  let snapshot: LoanSnapshot
  var summarizedByPerson = false
  private var loan: Loan { snapshot.loan }
  let showDetails: () -> Void
  private var borrowed: Bool { loan.direction == .borrowed }
  var body: some View {
    let pending = snapshot.pending
    let current = pending.first { !$0.unscheduled } ?? pending.first
    VStack(alignment: .leading, spacing: 12) {
      if !loan.borrowingTitle.isEmpty { Text(loan.borrowingTitle).font(.headline).padding(.trailing, 90) }
      LoanNoteHighlight(note: loan.note).padding(.trailing, 90)
      if let archivedOn = loan.archivedOn {
        HStack {
          Label("已归档 · " + archivedOn, systemImage: "archivebox").font(.callout).foregroundStyle(.secondary)
          Spacer()
          Button("查看历史", action: showDetails).buttonStyle(LedgerButtonStyle())
        }.padding(.trailing, 90)
        Text(contractTerms).font(LedgerTypography.context).foregroundStyle(.secondary)
      } else if snapshot.closed {
        Text(contractTerms).font(LedgerTypography.context).foregroundStyle(.secondary).padding(.trailing, 90)
        HStack {
          Label((snapshot.payments.map(\.date).max() ?? "") + " 结清", systemImage: "checkmark.circle.fill")
            .foregroundStyle(.teal)
          Spacer()
          Text(Money.format(snapshot.paidTotal)).font(.headline).monospacedDigit()
          Button("查看详情", action: showDetails).buttonStyle(LedgerButtonStyle())
        }
      } else if let current {
        if !summarizedByPerson { LoanRemainingPrincipal(snapshot: snapshot).padding(.trailing, 90) }
        Text(contractTerms).font(LedgerTypography.context).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.trailing, summarizedByPerson ? 90 : 0)
        LoanTimelineView(loan: loan, snapshot: snapshot)
        if !summarizedByPerson { LoanPaidSummary(snapshot: snapshot, compact: true) }
        HStack(spacing: 10) {
          VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
              Text(loan.start > snapshot.date ? "尚未起息" : LoanWording.currentAmount(current, borrowed: borrowed, on: snapshot.date))
                .font(LedgerTypography.context).foregroundStyle(.secondary)
              Text(Money.format(current.total)).font(LedgerTypography.recordAmount).monospacedDigit()
            }
            if !current.unscheduled {
              Text("本金 " + Money.format(current.principal) + " · " + (loan.creditCard == nil ? "利息 " : "手续费 ") + Money.format(current.interest))
                .font(LedgerTypography.context).foregroundStyle(.secondary).monospacedDigit()
            }
          }
          Spacer(minLength: 12)
          Button("查看详情", action: showDetails).buttonStyle(LedgerButtonStyle())
        }
      }
    }.padding(12).contentShape(Rectangle())
      .modifier(ExpandableCardInteraction(expanded: false, toggle: showDetails))
  }
  private var contractTerms: String {
    let interest = loan.stagedInterestDescription ?? loan.fixedMonthlyInterest.map { "每月利息 " + Money.format($0) }
      ?? loan.agreedInterest.map { "约定利息 " + Money.format($0) }
      ?? (loan.creditCard == nil ? "年利率 \(NSDecimalNumber(decimal: loan.annualRate).stringValue)%" : "")
    return ["原本金 " + Money.format(loan.principal),
      loan.creditCard == nil ? loan.repaymentDescription : "信用卡分期", interest,
      loan.isOnDemand ? "随借随还" : "共 \(loan.method == .lumpSum ? 1 : loan.months) 期"]
      .filter { !$0.isEmpty }.joined(separator: " · ")
  }
}


struct LoanNoteHighlight: View {
  let note: String
  var body: some View {
    if !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      HStack(alignment: .top, spacing: 9) {
        Image(systemName: "text.bubble.fill").foregroundStyle(Palette.accent)
        Text(note).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .font(.system(size: 15, weight: .medium)).padding(12)
      .background(Palette.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }
  }
}
