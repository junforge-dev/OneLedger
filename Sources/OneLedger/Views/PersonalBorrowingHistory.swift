import LedgerCore
import SwiftUI

struct PersonalBorrower: Identifiable {
  let name: String
  var id: String { name }
}

struct PersonalBorrowingHistory: View {
  let store: LedgerStore
  let person: String
  @Environment(\.dismiss) private var dismiss
  @State private var detail: Loan?
  private var snapshots: [LoanSnapshot] {
    store.loans.filter { !$0.isArchived && $0.isPersonalBorrowing && $0.person.trimmingCharacters(in: .whitespacesAndNewlines) == person }
      .map { store.loanSnapshot($0) }
  }
  var body: some View {
    let records = snapshots
    let totals = LoanPersonTotals(snapshots: records)
    let events = records.flatMap { snapshot -> [BorrowingEvent] in
      let loan = snapshot.loan
      let actualIDs = Set(loan.payments.map(\.id))
      let borrowed = BorrowingEvent(id: loan.id.uuidString, loan: loan, date: loan.start,
        title: loan.start > snapshot.date ? "计划借入" : "借入", amount: loan.principal,
        detail: loan.isOnDemand ? "随借随还" : (loan.method == .lumpSum ? "约定还款日 " : "首期还款日 ") + loan.firstDue)
      return [borrowed] + snapshot.payments.map { payment in
        let actual = actualIDs.contains(payment.id)
        return BorrowingEvent(id: loan.id.uuidString + (actual ? payment.id.uuidString : "assumed-\(payment.installment)"),
          loan: loan, date: payment.date, title: actual ? "还款" : "还款 · 默认已付",
          amount: payment.principal + payment.interest,
          detail: "本金 " + Money.format(payment.principal) + " · 利息 " + Money.format(payment.interest), isPayment: true)
      }
    }.sorted { ($0.date, $0.id) > ($1.date, $1.id) }
    VStack(spacing: 0) {
      HStack {
        Text(person + " · 借还明细").font(.title2.weight(.semibold))
        Spacer()
        Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
      }.padding(24)
      Divider()
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 20) {
          HStack {
            Metric(title: "剩余本金", value: Money.format(totals.remainingPrincipal))
            Metric(title: "累计已还本息", value: Money.format(totals.paidTotal), emphasized: false)
            Metric(title: "已付利息", value: Money.format(totals.paidInterest), emphasized: false)
          }
          Text("按日期查看每笔借入和还款；过期计划沿用默认已付规则。")
            .font(.caption).foregroundStyle(.secondary)
          ForEach(events) { event in
            HStack(spacing: 16) {
              Text(event.date).font(.callout).foregroundStyle(.secondary).frame(width: 90, alignment: .leading)
              VStack(alignment: .leading, spacing: 6) {
                Text(event.title).font(.headline)
                Text(event.detail).font(.caption).foregroundStyle(.secondary)
                if event.isPayment {
                  Text("对应借入 " + event.loan.start + " · " + Money.format(event.loan.principal))
                    .font(.caption).foregroundStyle(.secondary)
                }
              }
              Spacer()
              Text(Money.format(event.amount)).font(.title3.weight(.semibold)).monospacedDigit()
              Button("详情") { detail = event.loan }
            }.padding(.vertical, 8)
            Divider().opacity(0.45)
          }
        }.padding(24)
      }
    }.frame(width: 850, height: 650).buttonStyle(LedgerButtonStyle())
      .sheet(item: $detail) { LoanDetailView(store: store, original: $0) }
  }
}

private struct BorrowingEvent: Identifiable {
  let id: String
  let loan: Loan
  let date: String
  let title: String
  let amount: Int64
  let detail: String
  var isPayment = false
}

/// Keep legacy monthly balances reachable without offering new generic liabilities.
struct LegacyDebtRecordsSheet: View {
  let store: LedgerStore
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text("旧版余额记录保留在这里，不会自动转换或重复计入个人借入。")
          .font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
      }.padding(20)
      Divider()
      AssetsView(store: store, kind: .debt, legacyRecordsOnly: true)
    }.frame(width: 920, height: 680).buttonStyle(LedgerButtonStyle())
  }
}
