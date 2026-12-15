import Foundation
import LedgerCore

/// Cache only the latest value for each live loan. Value comparison also covers
/// edits, payments, receipt corrections and backup restoration; date covers rollover.
@MainActor final class LoanSnapshotCache {
  private var entries: [UUID: LoanSnapshot] = [:]
  func value(for loan: Loan, on date: String) -> LoanSnapshot {
    if let entry = entries[loan.id], entry.date == date, entry.loan == loan { return entry }
    let entry = LoanSnapshot(loan: loan, on: date)
    entries[loan.id] = entry
    return entry
  }
  func retain(_ ids: Set<UUID>) { entries = entries.filter { ids.contains($0.key) } }
}

extension LedgerStore {
  func loanSnapshot(_ loan: Loan) -> LoanSnapshot { loanCache.value(for: loan, on: currentDay) }
}
