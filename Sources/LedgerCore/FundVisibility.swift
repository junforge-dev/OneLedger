import Foundation

extension Ledger {
  /// Filter after merging the same fund across platforms, without affecting totals.
  public func visibleFundIDs(owner: UUID?, minimum: Int64, on date: String = Day.today) -> Set<UUID> {
    MonthlyValuationIndex(valuations: valuations, month: String(date.prefix(7)), on: date)
      .visibleFundIDs(assets, owner: owner, minimum: minimum)
  }
}
