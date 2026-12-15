import Foundation

/// One immutable calculation shared by summaries, records and timelines.
public final class LoanSnapshot {
  public let loan: Loan
  public let date: String
  public let schedule: [Installment]
  public let payments: [Payment]
  public let pending: [PendingLoanInstallment]
  public let balance: (principal: Int64, interest: Int64)
  public var current: PendingLoanInstallment? { pending.first { !$0.unscheduled } ?? pending.first }
  public var closed: Bool { pending.isEmpty }
  public let paidPrincipal: Int64
  public let paidInterest: Int64
  /// Only unpaid interest whose original installment date has arrived. A deferred
  /// unpaid receipt remains outstanding, while future planned interest stays in the plan.
  public var unpaidDueInterest: Int64 {
    guard loan.start <= date else { return 0 }
    return pending.filter { !$0.unscheduled && $0.installment.date <= date }.reduce(0) { $0 + $1.interest }
  }
  public var paidTotal: Int64 { paidPrincipal + paidInterest }
  public init(loan: Loan, on date: String) {
    self.loan = loan; self.date = date
    // Freeze historical calculations without changing the contract or recording a payment.
    let date = min(date, loan.archivedOn ?? date)
    schedule = loan.schedule(on: date)
    payments = loan.effectivePayments(on: date, schedule: schedule)
    let paid = payments.reduce((principal: Int64(0), interest: Int64(0))) {
      ($0.principal + $1.principal, $0.interest + $1.interest)
    }
    paidPrincipal = paid.principal; paidInterest = paid.interest
    pending = loan.pendingInstallments(schedule: schedule, payments: payments)
    balance = loan.balanceDue(on: date, schedule: schedule, payments: payments)
  }
}
