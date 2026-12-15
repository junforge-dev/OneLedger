import LedgerCore
import SwiftUI

struct LentReceiptSelection: Identifiable {
  var loan: Loan
  var row: Installment
  var received: Bool?
  var id: String { "\(loan.id)|\(row.number)" }
}
struct LentReceiptsView: View {
  let store: LedgerStore
  var counterparty: String? = nil
  var loanIDs: Set<UUID>? = nil
  @State private var month = String(Day.today.prefix(7))
  @State private var editing: LentReceiptSelection?
  private var loans: [Loan] {
    store.loans.filter { $0.direction == .lent && (!$0.isOnDemand || $0.hasMonthlyOnDemandInterest)
      && (counterparty == nil || $0.person.trimmingCharacters(in: .whitespacesAndNewlines) == counterparty)
      && (loanIDs?.contains($0.id) ?? true) }
  }
  private var months: [String] {
    Set(loans.flatMap { loan in store.loanSnapshot(loan).schedule.filter { $0.number > 0 }.flatMap { [String($0.date.prefix(7)), String(loan.dueDate(for: $0).prefix(7))] } } + [String(Day.today.prefix(7))]).sorted().reversed()
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        LedgerChoice(title: "收款月份", selection: $month, options: months.map { ($0, $0) }).frame(width: 180)
        Spacer()
        Text("到期后默认已收到，可逐期调整").font(.caption).foregroundStyle(.secondary)
      }
      let entries = loans.flatMap { loan in store.loanSnapshot(loan).schedule.filter {
        $0.number > 0 && ($0.date.hasPrefix(month) || loan.dueDate(for: $0).hasPrefix(month))
      }.map { LentReceiptSelection(loan: loan, row: $0) } }
      if entries.isEmpty { Text("这个月没有收款计划").foregroundStyle(.secondary).padding(.vertical, 10) }
      let groups = Dictionary(grouping: entries, by: { $0.loan.person.trimmingCharacters(in: .whitespacesAndNewlines) })
      ForEach(groups.keys.sorted(), id: \.self) { person in
        VStack(alignment: .leading, spacing: 8) {
          Text(person).font(.headline)
          ForEach((groups[person] ?? []).sorted { ($0.loan.start, $0.row.date) < ($1.loan.start, $1.row.date) }) { entry in
            receiptRow(entry)
          }
        }.padding(16).background(.background, in: RoundedRectangle(cornerRadius: 12))
          .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.07)))
      }
    }.sheet(item: $editing) { entry in
      LentReceiptEditor(store: store, loan: entry.loan, row: entry.row, received: entry.received)
    }
  }
  private func receiptRow(_ entry: LentReceiptSelection) -> some View {
        let loan = entry.loan
        let row = entry.row
        let received = !store.loanSnapshot(loan).pending.contains { $0.id == row.number }
        let correction = loan.receipt(for: row.number)
        return HStack(spacing: 16) {
          VStack(alignment: .leading, spacing: 5) {
            Text("原本金 " + Money.format(loan.principal) + " · " + loan.repaymentDescription).font(.callout.weight(.medium))
            Text("第 \(row.number) 期" + (loan.hasMonthlyOnDemandInterest ? " · 按月收息" : " / 共 \(loan.method == .lumpSum ? 1 : loan.months) 期") + " · " + (correction?.deferredDate.map { "改期至 " + $0 + " · 原定 " + row.date } ?? row.date))
              .font(.caption).foregroundStyle(.secondary)
            if let note = correction?.note, !note.isEmpty { Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            if correction?.reminderAt != nil && !received { Label("已设置提醒", systemImage: "bell").font(.caption).foregroundStyle(Palette.accent) }
          }.frame(maxWidth: .infinity, alignment: .leading)
          Text(Money.format(row.total)).monospacedDigit()
          Toggle(loan.isAssumedReceived(row) ? "默认已收到" : received ? "已收到" : loan.dueDate(for: row) > store.currentDay ? "未到期" : "未收到", isOn: Binding(
            get: { received }, set: { editing = LentReceiptSelection(loan: loan, row: row, received: $0) }
          )).toggleStyle(.checkbox).frame(width: 115, alignment: .leading)
          Button("延期 / 备注") { editing = entry }.buttonStyle(LedgerButtonStyle())
        }.padding(.vertical, 10)
  }
}
