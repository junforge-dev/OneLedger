import Foundation

extension Loan {
  public mutating func recordPrincipalRepayment(_ amount: Int64, on date: String, today: String = Day.today) throws {
    guard !isArchived, isOnDemand, amount > 0, Day.date(date) != nil, date >= start, date <= today else {
      throw LedgerError.invalid("请核对还本金额和日期；仅随借随还可登记还本")
    }
    var revised = self
    revised.payments.append(Payment(installment: hasMonthlyOnDemandInterest ? 0 : 1,
      date: date, principal: amount, interest: 0))
    try revised.validate()
    self = revised
  }

  /// Edit contract terms while keeping this record's identity and recorded history.
  public func revisingTerms(with draft: Loan) throws -> Loan {
    var revised = draft
    revised.id = id
    revised.owner = owner
    revised.direction = direction
    revised.archivedOn = archivedOn
    revised.displayOrder = displayOrder
    revised.payments = payments
    revised.receipts = receipts
    revised.attachmentSources = attachmentSources
    do { try revised.validate() }
    catch {
      if !payments.isEmpty || !(receipts ?? []).isEmpty {
        throw LedgerError.invalid("修改后的借贷信息与已有收付款或收款状态不兼容：" + error.localizedDescription)
      }
      throw error
    }
    return revised
  }

  public mutating func replacePayment(_ payment: Payment) throws {
    guard let index = payments.firstIndex(where: { $0.id == payment.id }) else {
      throw LedgerError.invalid("这笔收付款记录已不存在")
    }
    var revised = self
    revised.payments[index] = payment
    try revised.validate()
    self = revised
  }
}
