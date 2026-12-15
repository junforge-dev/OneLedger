import Foundation

/// Full monthly obligations for one counterparty, including historical settled contracts.
/// Callable principal appears only when an actual dated return has been recorded.
public struct LoanMonthlyHistory {
  public let currentMonth: String
  public let projectionEndMonth: String
  public let hasInterestProjection: Bool
  public let hasCallablePrincipal: Bool
  private let grouped: [String: [LoanDue]]

  public init(snapshots: [LoanSnapshot], person: String, direction: LoanDirection, on date: String) {
    currentMonth = String(date.prefix(7))
    projectionEndMonth = String(Day.addMonths(currentMonth + "-01", 12).prefix(7))
    let scoped = snapshots.filter {
      !$0.loan.isArchived && $0.loan.direction == direction
        && $0.loan.person.trimmingCharacters(in: .whitespacesAndNewlines) == person.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    hasCallablePrincipal = scoped.contains { $0.loan.isOnDemand }
    var items: [LoanDue] = []
    var projection = false
    for snapshot in scoped {
      let loan = snapshot.loan
      let contract = (loan.borrowingTitle.isEmpty ? "" : loan.borrowingTitle + " · ") + loan.start + " · 原本金 " + Money.format(loan.principal) + " · " + loan.repaymentDescription
      // Extend the rolling schedule enough to cover 12 full future reporting months.
      // Future-dated payments must not alter a projection made as of today.
      var projectionLoan = loan
      projectionLoan.payments = loan.payments.filter { $0.date <= date }
      let schedule = loan.hasMonthlyOnDemandInterest
        ? projectionLoan.schedule(on: Day.addMonths(date, 2)) : snapshot.reportingSchedule
      for row in schedule {
        guard !loan.isOnDemand || (loan.hasMonthlyOnDemandInterest && row.number > 0) else { continue }
        let month = LoanMonthlyCollection.collectionMonth(loan: loan, row: row)
        if loan.hasMonthlyOnDemandInterest && month > projectionEndMonth { continue }
        if loan.hasMonthlyOnDemandInterest && month > currentMonth && row.interest > 0 { projection = true }
        items.append(LoanDue(loan: loan.id, person: loan.person, installment: row.number,
          date: loan.dueDate(for: row), principal: row.principal, interest: row.interest,
          contract: contract, totalInstallments: loan.isOnDemand ? nil : (loan.method == .lumpSum ? 1 : loan.months),
          collectionMonth: month))
      }
      if loan.isOnDemand {
        for (index, payment) in loan.payments.enumerated() where payment.date <= date {
          // Monthly interest is already in the schedule; add only principal returns.
          let interest = loan.hasMonthlyOnDemandInterest ? 0 : payment.interest
          guard payment.principal + interest > 0 else { continue }
          items.append(LoanDue(loan: loan.id, person: loan.person, installment: -index - 1,
            date: payment.date, principal: payment.principal, interest: interest,
            contract: contract, collectionMonth: String(payment.date.prefix(7))))
        }
      }
    }
    hasInterestProjection = projection
    grouped = Dictionary(grouping: items, by: { $0.collectionMonth ?? String($0.date.prefix(7)) })
  }

  public func periods(all: Bool) -> [LoanDuePeriod] {
    let start: String
    let end: String
    if all {
      guard let first = grouped.keys.min(), let last = grouped.keys.max() else { return [] }
      start = first; end = last
    } else {
      start = String(Day.addMonths(currentMonth + "-01", -6).prefix(7))
      end = projectionEndMonth
    }
    var month = start
    var result: [LoanDuePeriod] = []
    while month <= end {
      result.append(LoanDuePeriod(month: month, items: (grouped[month] ?? []).sorted {
        ($0.date, $0.id) < ($1.date, $1.id)
      }))
      let next = String(Day.addMonths(month + "-01", 1).prefix(7))
      guard next > month else { break }
      month = next
    }
    return result
  }
}
