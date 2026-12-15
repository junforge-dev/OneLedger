import LedgerCore

/// New entries target the current obligation or callable principal. Editing
/// existing history retains its original installment, including settled rows.
enum LoanPaymentOptions {
  static func rows(snapshot: LoanSnapshot, editing: Bool) -> [Installment] {
    if editing { return snapshot.schedule }
    let current = snapshot.pending.first { !$0.unscheduled }?.id
    let allowed = Set(snapshot.pending.filter { $0.id == current || $0.unscheduled }.map(\.id))
    return snapshot.schedule.filter { allowed.contains($0.number) }
  }
}
