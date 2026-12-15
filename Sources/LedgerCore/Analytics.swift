import Foundation

public struct Totals {
  public var assets: Int64 = 0
  public var debt: Int64 = 0
  public var funds: Int64 = 0
  public var cash: Int64 = 0
  public var pension: Int64 = 0
  public var lent: Int64 = 0
  public var other: Int64 = 0
  public var net: Int64 { assets - debt }
}
public struct MonthlyInvestment {
  public var month: String
  public var value: Int64
  public var cost: Int64?
  public var holdingGain: Int64?
  public var netIn: Int64
  public var dividends: Int64
  public var fees: Int64
  public var profit: Int64?
  public var missing: Int
}
extension Ledger {
  public func totals(owner: UUID? = nil, on date: String = Day.today) -> Totals {
    totals(owner: owner, on: date, values: reportedAssetValues(on: date))
  }
  func totals(owner: UUID?, on date: String, values: [UUID: Valuation]) -> Totals {
    var t = Totals()
    for a in assets where owner == nil || a.owner == owner {
      guard let v = values[a.id] else { continue }
      switch a.kind {
      case .fund: t.funds += v.value
      case .cash: t.cash += v.value
      case .pension: t.pension += v.value
      case .debt: t.debt += v.value
      default: t.other += v.value
      }
    }
    for l in loans where owner == nil || l.owner == owner {
      if l.direction == .lent {
        t.lent += l.remaining(on: date)
      } else {
        t.debt += l.remaining(on: date)
      }
    }
    t.assets = t.funds + t.cash + t.pension + t.lent + t.other
    return t
  }
  public func month(
    _ month: String, owner: UUID? = nil, category: String? = nil, kind: AssetKind = .fund
  ) -> MonthlyInvestment {
    if kind == .pension { return pensionMonth(month, owner: owner) }
    let end = min(Day.monthEnd(month), Day.today)
    let prior = Day.monthEnd(Day.previousMonth(month))
    let selected = assets.filter {
      $0.kind == kind && (owner == nil || $0.owner == owner)
        && (category == nil || $0.category == category)
    }
    let snapshot = MonthlyValuationIndex(valuations: valuations, month: month, on: end)
    let previous = MonthlyValuationIndex(valuations: valuations, month: String(prior.prefix(7)), on: prior)
    let monthlyFlows = Dictionary(grouping: flows.filter { $0.date > prior && $0.date <= end }, by: \.asset)
    let recordedAssets = Set(valuations.map(\.asset))
    let recordedByEnd = Set(valuations.filter { $0.date <= end }.map(\.asset))
    let confirmed = Set(confirmations.filter { $0.month == month }.map(\.asset))
    var value: Int64 = 0
    var cost: Int64 = 0
    var gain: Int64 = 0
    var netIn: Int64 = 0
    var div: Int64 = 0
    var fees: Int64 = 0
    var profit: Int64 = 0
    var missing = 0
    var costKnown = true
    var gainKnown = true
    var active = 0
    for a in selected {
      let fs = monthlyFlows[a.id] ?? []
      let buys = fs.filter { $0.kind == .buy }.reduce(0, { $0 + $1.amount })
      let sells = fs.filter { $0.kind == .sell }.reduce(0, { $0 + $1.amount })
      let ds = fs.filter { $0.kind == .dividend }.reduce(0, { $0 + $1.amount })
      let fee = fs.filter { $0.kind == .fee }.reduce(0, { $0 + $1.amount })
      netIn += buys - sells
      div += ds
      fees += fee
      guard let v = snapshot.values[a.id] else {
        // A holding with cash movements but no valuation must not disappear
        // from coverage and make the other holdings look like a complete report.
        if !fs.isEmpty || recordedByEnd.contains(a.id) || !recordedAssets.contains(a.id) {
          missing += 1
        }
        continue
      }
      active += 1
      value += v.value
      // Snapshot totals describe this month's recorded holdings. Missing other
      // holdings affect profit coverage, not the known values in this snapshot.
      if let c = v.holdingCost { cost += c } else { costKnown = false }
      if let g = v.gain { gain += g } else { gainKnown = false }
      // Investment profit still requires comparable month-end records and confirmed cash flows.
      if let start = previous.values[a.id], start.date == prior, v.date == end,
        confirmed.contains(a.id),
        (v.pending ?? 0) == 0, (start.pending ?? 0) == 0
      {
        profit += v.value - start.value - buys + sells + ds - fee
      } else {
        missing += 1
      }
    }
    return MonthlyInvestment(
      month: month, value: value, cost: costKnown && active > 0 ? cost : nil,
      holdingGain: gainKnown && active > 0 ? gain : nil, netIn: netIn, dividends: div, fees: fees,
      profit: missing == 0 && active > 0 ? profit : nil, missing: missing)
  }
}
