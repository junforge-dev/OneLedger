import Foundation

/// A read-only comparison. An explicitly recorded zero and a missing value have
/// very different meanings, even though both contribute zero to today's totals.
public struct BalanceReview {
  public enum Status: String {
    case missing = "未计入"
    case activity = "有流水待估值"
    case carried = "沿用"
    case cleared = "已清零"
    case new = "新增登记"
    case recorded = "已登记"
    public var pending: Bool { self == .missing || self == .carried || self == .activity }
  }
  public struct Line: Identifiable {
    public let asset: Asset
    public let ownerName: String
    public let previous: Valuation?
    public let current: Valuation?
    public let status: Status
    public var id: UUID { asset.id }
  }
  public struct Change: Identifiable {
    public let id: String
    public let previous: Int64
    public let current: Int64
    public let liability: Bool
    public var impact: Int64 { liability ? previous - current : current - previous }
  }
  public let date: String
  public let previousDate: String
  public let previous: Totals?
  public let current: Totals
  public let lines: [Line]
  public var pendingCount: Int { lines.lazy.filter { $0.status.pending }.count }
  public var netChange: Int64? { previous.map { current.net - $0.net } }
  public var changes: [Change] {
    guard let p = previous else { return [] }
    return [
      Change(id: "基金", previous: p.funds, current: current.funds, liability: false),
      Change(id: "现金与存款", previous: p.cash, current: current.cash, liability: false),
      Change(id: "个人养老金", previous: p.pension, current: current.pension, liability: false),
      Change(id: "黄金及其他", previous: p.other, current: current.other, liability: false),
      Change(id: "借出本金", previous: p.lent, current: current.lent, liability: false),
      Change(id: "总负债", previous: p.debt, current: current.debt, liability: true),
    ]
  }
}

extension Ledger {
  public func balanceReview(owner: UUID? = nil, on date: String) -> BalanceReview {
    let month = String(date.prefix(7))
    let prior = Day.monthEnd(Day.previousMonth(month))
    let before = reportedAssetValues(on: prior)
    let now = reportedAssetValues(on: date)
    let accounts = assets.filter { owner == nil || $0.owner == owner }
    let names = Dictionary(uniqueKeysWithValues: people.map { ($0.id, $0.name) })
    var moved = Set(flows.lazy.filter { prior < $0.date && $0.date <= date }.map(\.asset))
    for item in pensionMovements ?? [] where prior < item.date && item.date <= date {
      moved.insert(item.asset)
    }
    let lines = accounts.compactMap { asset -> BalanceReview.Line? in
      let previous = before[asset.id], current = now[asset.id]
      let status: BalanceReview.Status
      if let current, current.date > prior {
        if current.value == 0 { status = .cleared }
        else { status = previous == nil ? .new : .recorded }
      } else if moved.contains(asset.id) {
        status = .activity
      } else if let previous, previous.value != 0 {
        status = current == nil ? .missing : .carried
      } else {
        return nil
      }
      return .init(asset: asset, ownerName: names[asset.owner] ?? "", previous: previous,
        current: current, status: status)
    }.sorted { a, b in
      if a.status.pending != b.status.pending { return a.status.pending }
      if (a.current == nil) != (b.current == nil) { return a.current == nil }
      return (a.ownerName, a.asset.kind.rawValue, a.asset.account, a.asset.name, a.asset.code) <
        (b.ownerName, b.asset.kind.rawValue, b.asset.account, b.asset.name, b.asset.code)
    }
    let old = totals(owner: owner, on: prior, values: before)
    let hasPrior = accounts.contains { before[$0.id] != nil } || old.lent != 0 || old.debt != 0
    return BalanceReview(date: date, previousDate: prior, previous: hasPrior ? old : nil,
      current: totals(owner: owner, on: date, values: now), lines: lines)
  }

  /// Cash-entry hints reuse account identities, without copying notes or making a valuation.
  public func previousCashAccounts(owner: UUID, on date: String) -> [BalanceReview.Line] {
    balanceReview(owner: owner, on: date).lines.filter {
      $0.asset.kind == .cash && $0.status.pending && ($0.previous?.value ?? 0) > 0
    }
  }
}
