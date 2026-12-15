import LedgerCore
import SwiftUI

struct LentReceiptEditor: View {
  let store: LedgerStore
  let loan: Loan
  let row: Installment
  @Environment(\.dismiss) private var dismiss
  @State private var received: Bool
  @State private var receivedDate: Date
  @State private var deferred: Bool
  @State private var dueDate: Date
  @State private var remind: Bool
  @State private var reminderAt: Date
  @State private var note: String
  @State private var attachments: [URL] = []
  @State private var hashes: [String]
  @State private var issue = ""
  @State private var saving = false
  private var paidInFull: Bool {
    let actual = loan.payments.filter { $0.installment == row.number && $0.date <= Day.today }
    return actual.reduce(0) { $0 + $1.principal + $1.interest } >= row.total
  }
  init(store: LedgerStore, loan: Loan, row: Installment, received: Bool? = nil) {
    self.store = store; self.loan = loan; self.row = row
    let correction = loan.receipt(for: row.number)
    let left = loan.outstanding(row)
    let due = Day.date(correction?.deferredDate ?? row.date) ?? Date()
    self._received = State(initialValue: received ?? (left.principal + left.interest == 0))
    self._receivedDate = State(initialValue: Day.date(correction?.receivedDate ?? (received == nil && loan.isAssumedReceived(row) ? row.date : Day.today)) ?? Date())
    self._deferred = State(initialValue: correction?.deferredDate != nil)
    self._dueDate = State(initialValue: correction?.deferredDate != nil ? due : max(due, Calendar.current.startOfDay(for: Date())))
    self._remind = State(initialValue: correction?.reminderAt != nil)
    self._reminderAt = State(initialValue: correction?.reminderAt ?? max((Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: due) ?? due), Date().addingTimeInterval(3600)))
    self._note = State(initialValue: correction?.note ?? "")
    self._hashes = State(initialValue: correction?.attachmentSources ?? [])
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      Text(loan.person + " · 第 \(row.number) 期").font(.title2.weight(.semibold))
      Text("原定 " + row.date + " · " + Money.format(row.total)).foregroundStyle(.secondary)
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          Toggle("本期已收到", isOn: $received).toggleStyle(.checkbox)
          if paidInFull && !received {
            Text("本期已有完整的实际收款记录；请保留已收到状态。").foregroundStyle(.orange).font(.caption)
          }
          if received {
            LedgerDateField("收款日期", selection: $receivedDate, upperBound: Date())
          } else {
            Toggle("更改收款日期", isOn: $deferred).toggleStyle(.checkbox)
            if deferred {
              LedgerDateField("改期至", selection: $dueDate)
                .onChange(of: dueDate) { _, value in
                  reminderAt = max((Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: value) ?? value), Date().addingTimeInterval(3600))
                }
            }
            Toggle("提醒我确认收款", isOn: $remind).toggleStyle(.checkbox)
            if remind {
              DatePicker("提醒时间", selection: $reminderAt, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                .datePickerStyle(.field)
            }
          }
          LoanNotesFields(note: $note, attachments: $attachments)
          if !hashes.isEmpty { LoanAttachmentStrip(store: store, hashes: hashes) }
        }.padding(2)
      }
      if !issue.isEmpty { Text(issue).font(.caption).foregroundStyle(.orange) }
      HStack {
        Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
        Spacer()
        Button(saving ? "保存中…" : "保存") { Task { await save() } }
          .buttonStyle(LedgerButtonStyle(prominent: true)).disabled(saving || (paidInFull && !received))
          .keyboardShortcut(.defaultAction)
      }
    }.padding(24).frame(width: 560, height: 640).buttonStyle(LedgerButtonStyle()).disabled(saving)
  }
  @MainActor private func save() async {
    saving = true; defer { saving = false }
    do {
      if !received && deferred && dueDate.ledgerDay < row.date { throw LedgerError.invalid("延期日期不能早于原定收款日") }
      if !received && remind {
        guard reminderAt > Date() else { throw LedgerError.invalid("请选择未来的提醒时间") }
        try await ReceiptReminders.shared.authorize()
      }
      let entry = LentReceipt(installment: row.number, received: received,
        receivedDate: received ? receivedDate.ledgerDay : nil,
        deferredDate: deferred ? dueDate.ledgerDay : nil, note: note, attachmentSources: hashes,
        reminderAt: !received && remind ? reminderAt : nil)
      try store.saveReceipt(loanID: loan.id, receipt: entry, attachments: attachments)
      dismiss()
    } catch { issue = error.localizedDescription }
  }
}
