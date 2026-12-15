import Foundation

extension Ledger {
  /// A report can reuse a whole month's holdings. Editing and screenshot import
  /// continue to look up actual records strictly inside their selected month.
  public func reportedAssetValues(on date: String) -> [UUID: Valuation] {
    struct Group: Hashable { let owner: UUID; let kind: AssetKind }
    let groups = Dictionary(uniqueKeysWithValues: assets.map { ($0.id, Group(owner: $0.owner, kind: $0.kind)) })
    let month = date.prefix(7)
    var newest: [Group: Substring] = [:]
    var latest: [UUID: Valuation] = [:]
    for value in valuations where value.date <= date {
      guard let group = groups[value.asset] else { continue }
      let source = value.date.prefix(7)
      if group.kind == .debt && source != month { continue }
      if newest[group].map({ source > $0 }) ?? true { newest[group] = source }
      if latest[value.asset].map({ value.date > $0.date }) ?? true { latest[value.asset] = value }
    }
    return latest.filter { id, value in
      groups[id].flatMap { newest[$0] } == value.date.prefix(7)
    }
  }

  public func hasReportableBalances(owner: UUID?, on date: String) -> Bool {
    let values = reportedAssetValues(on: date)
    return assets.contains { (owner == nil || $0.owner == owner) && values[$0.id] != nil }
      || loans.contains { (owner == nil || $0.owner == owner) && $0.remaining(on: date) > 0 }
  }
}
