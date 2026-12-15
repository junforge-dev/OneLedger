import Foundation

/// A user correction for one installment. An unpaid correction never auto-expires.
public struct LentReceipt: Codable, Hashable {
  public var installment: Int
  public var received: Bool
  public var receivedDate: String?
  public var deferredDate: String?
  public var note: String
  public var attachmentSources: [String]
  public var reminderAt: Date?
  public init(installment: Int, received: Bool, receivedDate: String? = nil,
              deferredDate: String? = nil, note: String = "", attachmentSources: [String] = [], reminderAt: Date? = nil) {
    self.installment = installment; self.received = received; self.receivedDate = receivedDate
    self.deferredDate = deferredDate; self.note = note; self.attachmentSources = attachmentSources; self.reminderAt = reminderAt
  }
}

extension Loan {
  public func receipt(for number: Int) -> LentReceipt? { receipts?.first { $0.installment == number } }
  public func dueDate(for row: Installment) -> String {
    direction == .lent ? receipt(for: row.number)?.deferredDate ?? row.date : row.date
  }
  public func isAssumedReceived(_ row: Installment, on date: String = Day.today) -> Bool {
    direction == .lent && isAssumedPaid(row, on: date)
  }
  /// Only dated obligations expire; callable principal has no due date.
  public func isAssumedPaid(_ row: Installment, on date: String = Day.today) -> Bool {
    (!isOnDemand || (hasMonthlyOnDemandInterest && row.number > 0))
      && receipt(for: row.number) == nil && row.date < date
      && !payments.contains { $0.installment == row.number }
  }
  /// Derived settlements do not mutate the actual ledger or duplicate partial payments.
  public func effectivePayments(on date: String = Day.today) -> [Payment] {
    return effectivePayments(on: date, schedule: schedule(on: date))
  }
  func effectivePayments(on date: String, schedule: [Installment]) -> [Payment] {
    var result = payments.filter { $0.date <= date }
    let corrections = Dictionary((receipts ?? []).map { ($0.installment, $0) }, uniquingKeysWith: { first, _ in first })
    let actualNumbers = Set(payments.map(\.installment))
    let actual = Dictionary(grouping: result, by: \.installment)
    for row in schedule {
      let correction = corrections[row.number]
      let receivedDate = correction?.received == true ? correction?.receivedDate : nil
      let dated = !isOnDemand || (hasMonthlyOnDemandInterest && row.number > 0)
      let assumed = dated && correction == nil && row.date < date && !actualNumbers.contains(row.number)
      guard assumed || (receivedDate != nil && receivedDate! <= date) else { continue }
      let paid = actual[row.number] ?? []
      let principal = row.principal - paid.reduce(0) { $0 + $1.principal }
      let interest = row.interest - paid.reduce(0) { $0 + $1.interest }
      if principal + interest > 0 {
        result.append(Payment(installment: row.number, date: receivedDate ?? row.date, principal: principal, interest: interest))
      }
    }
    return result
  }
  public func validateReceipts() throws {
    let rows = receipts ?? []
    guard rows.isEmpty || direction == .lent,
      Set(rows.map(\.installment)).count == rows.count else { throw LedgerError.invalid("收款状态只能用于借出，每期只能记录一次") }
    for row in rows {
      let validInstallment = hasMonthlyOnDemandInterest ? schedule.contains { $0.number == row.installment && $0.number > 0 } : (1...(method == .lumpSum ? 1 : months)).contains(row.installment)
      guard validInstallment,
        row.receivedDate == nil || (Day.date(row.receivedDate!) != nil && row.receivedDate! >= start),
        !row.received || row.receivedDate != nil,
        row.deferredDate == nil || (Day.date(row.deferredDate!) != nil && row.deferredDate! >= (schedule.first { $0.number == row.installment }?.date ?? firstDue)),
        row.reminderAt == nil || (!row.received && row.reminderAt!.timeIntervalSince1970.isFinite),
        Set(row.attachmentSources).count == row.attachmentSources.count else {
        throw LedgerError.invalid("请核对该期收款状态、延期日期与提醒时间")
      }
    }
  }
}
