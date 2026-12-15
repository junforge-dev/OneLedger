import Foundation

public struct PensionHolding: Codable, Identifiable, Hashable {
  public var id = UUID()
  public var name: String
  public var value: Int64
  public var gain: Int64?
  public var holdingCost: Int64? { Money.holdingPrincipal(value: value, gain: gain) }
  public init(name: String, value: Int64, gain: Int64?) { self.name = name; self.value = value; self.gain = gain }
}
public struct PensionSnapshot: Codable, Identifiable, Hashable {
  public var id = UUID()
  public var asset: UUID
  public var date: String
  public var total: Int64
  public var gain: Int64?
  public var cash: Int64
  public var holdings: [PensionHolding]
  public var source: String?
  public var sources: [String]? = nil
  public var imageSources: [String] { Array(Set((sources ?? []) + (source.map { [$0] } ?? []))).sorted() }
  public var complete: Bool { cash + holdings.reduce(0) { $0 + $1.value } == total }
  public init(asset: UUID, date: String, total: Int64, gain: Int64?, cash: Int64, holdings: [PensionHolding], source: String? = nil) {
    self.asset = asset; self.date = date; self.total = total; self.gain = gain; self.cash = cash; self.holdings = holdings; self.source = source
  }
}
public enum PensionMovementKind: String, Codable, CaseIterable, Identifiable {
  case deposit = "缴存"
  case withdrawal = "领取"
  public var id: String { rawValue }
}
public struct PensionMovement: Codable, Identifiable, Hashable {
  public var id = UUID()
  public var asset: UUID
  public var date: String
  public var kind: PensionMovementKind
  public var amount: Int64
  public var note: String
  public init(asset: UUID, date: String, kind: PensionMovementKind, amount: Int64, note: String = "") {
    self.asset = asset; self.date = date; self.kind = kind; self.amount = amount; self.note = note
  }
}
extension Ledger {
  public func pensionDeposits(owner: UUID, year: String) -> Int64 {
    let ids = Set(assets.filter { $0.owner == owner && $0.kind == .pension }.map(\.id))
    return (pensionMovements ?? []).filter { ids.contains($0.asset) && $0.date.hasPrefix(year + "-") && $0.kind == .deposit }.reduce(0) { $0 + $1.amount }
  }
  public mutating func putPension(_ snapshot: PensionSnapshot, note: String? = nil) {
    let userNote = note ?? valuations.first { $0.asset == snapshot.asset && $0.date == snapshot.date }?.userNote ?? ""
    var snapshots = pensionSnapshots ?? []
    snapshots.removeAll { $0.asset == snapshot.asset && $0.date == snapshot.date }
    snapshots.append(snapshot)
    pensionSnapshots = snapshots
    // Only the containing account contributes to total assets, never the product rows.
    put(Valuation(asset: snapshot.asset, date: snapshot.date, value: snapshot.total, gain: snapshot.gain, source: snapshot.source, note: userNote))
  }
  public func pensionProfit(asset: UUID, month: String) -> Int64? {
    let previous = Day.monthEnd(Day.previousMonth(month))
    let end = min(Day.today, Day.monthEnd(month))
    guard let before = latest(asset, on: previous), before.date == previous,
      let after = latest(asset, on: end), after.date == end,
      confirmations.contains(where: { $0.asset == asset && $0.month == month }) else { return nil }
    let movements = (pensionMovements ?? []).filter { $0.asset == asset && $0.date > previous && $0.date <= end }
    let net = movements.reduce(Int64(0)) { $0 + ($1.kind == .deposit ? $1.amount : -$1.amount) }
    return after.value - before.value - net
  }
  public func validatePension() throws {
    let ids = Set(assets.filter { $0.kind == .pension }.map(\.id))
    let snapshots = pensionSnapshots ?? []
    let movements = pensionMovements ?? []
    guard Set(snapshots.map(\.id)).count == snapshots.count,
      Set(snapshots.map { "\($0.asset)|\($0.date)" }).count == snapshots.count,
      Set(movements.map(\.id)).count == movements.count else { throw LedgerError.invalid("养老金记录重复") }
    for s in snapshots {
      guard ids.contains(s.asset), Day.date(s.date) != nil, s.total >= 0, s.total <= 100_000_000_000_000,
        s.cash >= 0, s.cash <= s.total, s.holdings.count < 1000,
        s.gain == nil || (-100_000_000_000_000...100_000_000_000_000).contains(s.gain!),
        s.imageSources.allSatisfy({ hash in sources.contains(where: { $0.id == hash }) }),
        s.holdings.allSatisfy({ !$0.name.isEmpty && $0.value >= 0 && $0.value <= 100_000_000_000_000 && ($0.gain == nil || (-100_000_000_000_000...100_000_000_000_000).contains($0.gain!)) })
      else { throw LedgerError.invalid("养老金持仓明细无效") }
      guard s.cash + s.holdings.reduce(0, { $0 + $1.value }) <= s.total else { throw LedgerError.invalid("养老金明细与余额之和超过账户总额，请核对截图") }
    }
    guard movements.allSatisfy({ ids.contains($0.asset) && Day.date($0.date) != nil && $0.amount > 0 && $0.amount <= 100_000_000_000_000 }) else { throw LedgerError.invalid("养老金缴存或领取记录无效") }
    for person in people {
      for year in Set(movements.map { String($0.date.prefix(4)) }) {
        guard pensionDeposits(owner: person.id, year: year) <= 1_200_000 else { throw LedgerError.invalid("\(year) 年已记录缴存超过 12,000 元，请核对日期、金额或重复记录") }
      }
    }
  }
}

extension Ledger {
  public func pensionMonth(_ month: String, owner: UUID?) -> MonthlyInvestment {
    let end = min(Day.monthEnd(month), Day.today)
    let selected = assets.filter { $0.kind == .pension && (owner == nil || $0.owner == owner) }
    let ids = Set(selected.map(\.id))
    let values = selected.compactMap { valuation($0.id, in: month, on: end) }
    let moves = (pensionMovements ?? []).filter { ids.contains($0.asset) && $0.date <= end }
    let monthly = moves.filter { $0.date.hasPrefix(month + "-") }
    let profits = selected.compactMap { pensionProfit(asset: $0.id, month: month) }
    let costs = values.compactMap { Money.holdingPrincipal(value: $0.value, gain: $0.gain) }
    return MonthlyInvestment(month: month, value: values.reduce(0) { $0 + $1.value },
      cost: values.isEmpty || costs.count != values.count ? nil : costs.reduce(0,+),
      holdingGain: values.isEmpty || values.contains { $0.gain == nil } ? nil : values.reduce(0) { $0 + ($1.gain ?? 0) },
      netIn: monthly.reduce(0) { $0 + ($1.kind == .deposit ? $1.amount : -$1.amount) }, dividends: 0, fees: 0,
      profit: profits.isEmpty || profits.count != selected.count ? nil : profits.reduce(0,+), missing: selected.count - profits.count)
  }
}

extension PensionSnapshot {
  /// Combine overlapping pages in the same import batch without adding an account twice.
  public func merging(_ page: PensionSnapshot) throws -> PensionSnapshot {
    guard asset == page.asset, date == page.date, total == page.total, cash == page.cash,
      gain == nil || page.gain == nil || gain == page.gain else {
      throw LedgerError.invalid("同批养老金截图的账户总额、收益或余额不一致，请分别按实际日期导入")
    }
    var merged = self
    merged.gain = gain ?? page.gain
    merged.sources = Array(Set(imageSources + page.imageSources)).sorted()
    for holding in page.holdings {
      if let previous = merged.holdings.first(where: { Asset.normalized($0.name) == Asset.normalized(holding.name) }) {
        guard previous.value == holding.value, previous.gain == holding.gain else {
          throw LedgerError.invalid("\(holding.name) 在养老金截图中出现不同金额，请核对")
        }
      } else { merged.holdings.append(holding) }
    }
    guard merged.cash + merged.holdings.reduce(0, { $0 + $1.value }) <= total else {
      throw LedgerError.invalid("合并后的养老金产品金额超过账户总额，请核对是否重复或来自不同日期")
    }
    return merged
  }
}
