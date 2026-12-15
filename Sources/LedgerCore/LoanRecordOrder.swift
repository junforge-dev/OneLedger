import Foundation

public enum LoanRecordOrder {
  public static func sorted(_ loans: [Loan]) -> [Loan] {
    loans.sorted {
      let lhs = $0.displayOrder ?? Int.max, rhs = $1.displayOrder ?? Int.max
      if lhs != rhs { return lhs < rhs }
      return ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString)
    }
  }
}

extension Ledger {
  /// A drop changes only the order within the same person's loan category.
  public mutating func moveLoan(_ id: UUID, relativeTo targetID: UUID, after: Bool) throws {
    guard id != targetID else { return }
    guard let source = loans.first(where: { $0.id == id }),
      let target = loans.first(where: { $0.id == targetID }) else {
      throw LedgerError.invalid("借贷记录已不存在")
    }
    func sameGroup(_ loan: Loan) -> Bool {
      loan.owner == target.owner && loan.direction == target.direction
        && loan.isPersonalBorrowing == target.isPersonalBorrowing
        && loan.person.trimmingCharacters(in: .whitespacesAndNewlines)
          == target.person.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    guard sameGroup(source) else { throw LedgerError.invalid("只能调整同一人名下借贷的顺序") }
    var ordered = LoanRecordOrder.sorted(loans.filter(sameGroup)).map(\.id)
    ordered.removeAll { $0 == id }
    guard let targetIndex = ordered.firstIndex(of: targetID) else { return }
    ordered.insert(id, at: targetIndex + (after ? 1 : 0))
    let ranks = Dictionary(uniqueKeysWithValues: ordered.enumerated().map { ($0.element, $0.offset) })
    for index in loans.indices {
      if let rank = ranks[loans[index].id] { loans[index].displayOrder = rank }
    }
  }
}
