import Foundation

extension Ledger {
  /// Filling in a missing fund code must not create a second holding. An exact
  /// code remains authoritative; fallback names must be unique within a book/account.
  public func matchingAsset(_ incoming: Asset) throws -> Asset? {
    if let exact = assets.first(where: { $0.identity == incoming.identity }) { return exact }
    let candidates = assets.filter {
      $0.owner == incoming.owner && $0.account == incoming.account && $0.kind == incoming.kind
        && Asset.normalized($0.name) == Asset.normalized(incoming.name)
        && ($0.code.isEmpty || incoming.code.isEmpty)
    }
    guard candidates.count <= 1 else {
      throw LedgerError.invalid("\(incoming.name) 对应多个持仓，请补充基金代码或区分名称")
    }
    return candidates.first
  }
  public func hasRecords(in month: String, owner: UUID? = nil, on date: String? = nil) -> Bool {
    let end = date ?? min(Day.monthEnd(month), Day.today)
    return assets.contains { (owner == nil || $0.owner == owner) && valuation($0.id, in: month, on: end) != nil }
      || loans.contains { (owner == nil || $0.owner == owner) && $0.recognizesPrincipal(on: end) && $0.remaining(on: end) > 0 }
  }
}
