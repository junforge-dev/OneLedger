import Foundation

public struct LentReminder: Identifiable {
  public var id: String
  public var person: String
  public var installment: Int
  public var date: Date
}
extension Ledger {
  public func lentReminders(after now: Date) -> [LentReminder] {
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.timeZone = .current
    formatter.dateFormat = "yyyy-MM-dd"
    let day = formatter.string(from: now)
    return loans.filter { !$0.isArchived && $0.direction == .lent }.flatMap { loan in
      (loan.receipts ?? []).compactMap { receipt -> LentReminder? in
        guard !receipt.received, let date = receipt.reminderAt, date > now,
          let row = loan.schedule.first(where: { $0.number == receipt.installment }) else { return nil }
        let left = loan.outstanding(row, on: day)
        guard left.principal + left.interest > 0 else { return nil }
        return LentReminder(id: "oneledger.receipt.\(loan.id).\(row.number)", person: loan.person, installment: row.number, date: date)
      }
    }.sorted { $0.date < $1.date }
  }
}
