import Foundation

public struct PensionHistoryPoint: Identifiable {
  public var month: String
  public var value: Int64
  public var cost: Int64?
  public var gain: Int64?
  public var oldestDate: String
  public var id: String { month }
}

extension Ledger {
  /// Positions recorded in each month. Changes in holding gain are not cash-flow-adjusted investment profit.
  public func pensionHistory(owner: UUID?, asset: UUID? = nil, on date: String = Day.today) -> [PensionHistoryPoint] {
    let ids = Set(assets.filter { $0.kind == .pension && (owner == nil || $0.owner == owner) && (asset == nil || $0.id == asset) }.map(\.id))
    let records = valuations.filter { ids.contains($0.asset) && $0.date <= date }
    let months = Set(records.map { String($0.date.prefix(7)) }).sorted()
    return months.map { month in
      let end = min(Day.monthEnd(month), date)
      let values = ids.compactMap { valuation($0, in: month, on: end) }
      let complete = values.count == ids.count && !values.isEmpty
      let costs = values.compactMap { Money.holdingPrincipal(value: $0.value, gain: $0.gain) }
      let gains = values.compactMap(\.gain)
      return PensionHistoryPoint(month: month, value: values.reduce(0) { $0 + $1.value },
        cost: complete && costs.count == values.count ? costs.reduce(0,+) : nil,
        gain: complete && gains.count == values.count ? gains.reduce(0,+) : nil,
        oldestDate: values.map(\.date).min() ?? end)
    }
  }
}
