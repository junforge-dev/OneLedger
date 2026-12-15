import Foundation

/// Latest recorded value per asset within one month. Build once, then use O(1)
/// lookups for sorting, grouping and rendering without carrying older balances.
public struct MonthlyValuationIndex {
  public let month: String
  public let date: String
  public let values: [UUID: Valuation]
  public init(valuations: [Valuation], month: String, on date: String) {
    self.month = month; self.date = date
    var result: [UUID: Valuation] = [:]
    let prefix = month + "-"
    for value in valuations where value.date <= date && value.date.hasPrefix(prefix) {
      if let previous = result[value.asset], previous.date >= value.date { continue }
      result[value.asset] = value
    }
    values = result
  }
  public func holdingSummaries(_ assets: [Asset], grouping: HoldingGrouping = .fund) -> [HoldingSummary] {
    let recorded = assets.filter { values[$0.id] != nil }
    return Dictionary(grouping: recorded) { asset in
      switch grouping {
      case .fund: return asset.code.isEmpty ? Asset.normalized(asset.name) : asset.code
      case .category: return asset.category
      case .account: return asset.account
      }
    }.map { key, entries in
      let valuations = entries.compactMap { values[$0.id] }
      let costs = valuations.compactMap(\.holdingCost), gains = valuations.compactMap(\.gain)
      return HoldingSummary(id: key, name: grouping == .fund ? entries.map(\.name).min()! : key,
        assets: entries.sorted { ($0.account, $0.name) < ($1.account, $1.name) },
        value: valuations.reduce(0) { $0 + $1.value },
        cost: costs.count == valuations.count ? costs.reduce(0, +) : nil,
        gain: gains.count == valuations.count ? gains.reduce(0, +) : nil)
    }
  }
  public func visibleFundIDs(_ assets: [Asset], owner: UUID?, minimum: Int64) -> Set<UUID> {
    let funds = assets.filter { $0.kind == .fund && (owner == nil || $0.owner == owner) }
    let groups = Dictionary(grouping: funds) { $0.code.isEmpty ? Asset.normalized($0.name) : $0.code }
    return Set(groups.values.filter { entries in
      let amounts = entries.compactMap { values[$0.id]?.value }
      return amounts.isEmpty || amounts.reduce(0, +) >= minimum
    }.flatMap { $0.map(\.id) })
  }
}
