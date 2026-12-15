import LedgerCore

enum LoanRecordStatus: String, CaseIterable {
  case active = "进行中"
  case overdue = "到期未清"
  case settled = "已结清"
  case archived = "已归档"

  init(_ snapshot: LoanSnapshot) {
    if snapshot.loan.isArchived {
      self = .archived
    } else if snapshot.closed {
      self = .settled
    } else if !snapshot.loan.isOnDemand && snapshot.pending.allSatisfy({ $0.date < snapshot.date }) {
      self = .overdue
    } else {
      self = .active
    }
  }
}
