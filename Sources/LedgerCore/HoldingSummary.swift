import Foundation

public enum HoldingGrouping: Int, CaseIterable { case fund, category, account }

public struct HoldingSummary: Identifiable {
  public var id: String
  public var name: String
  public var assets: [Asset]
  public var value: Int64
  public var cost: Int64?
  public var gain: Int64?
}

extension Ledger {
  /// Display grouping never changes account-level holdings or their identities.
  public func holdingSummaries(_ assets: [Asset], in month: String, on date: String,
    grouping: HoldingGrouping = .fund) -> [HoldingSummary] {
    MonthlyValuationIndex(valuations: valuations, month: month, on: date)
      .holdingSummaries(assets, grouping: grouping)
  }
}
