import Foundation

public struct ImportRecord {
  public var asset: Asset
  public var valuation: Valuation
  public init(asset: Asset, valuation: Valuation) {
    self.asset = asset
    self.valuation = valuation
  }
}
extension Ledger {
  /// Stage the entire batch before assigning it so a late conflict cannot partially import.
  public mutating func applyImport(_ records: [ImportRecord], replacingMonth: Bool = false) throws -> (
    added: Int, duplicates: Int
  ) {
    var next = self
    var added = 0
    var duplicates = 0
    var reviewed: [String: Valuation] = [:]
    for record in records {
      var asset = record.asset
      var v = record.valuation
      if var existing = try next.matchingAsset(asset) {
        if existing.code.isEmpty, !asset.code.isEmpty {
          existing.code = asset.code
          if let index = next.assets.firstIndex(where: { $0.id == existing.id }) { next.assets[index] = existing }
        }
        asset = existing
      } else {
        next.assets.append(asset)
      }
      v.asset = asset.id
      if replacingMonth {
        let month = String(v.date.prefix(7))
        let key = asset.id.uuidString + "|" + month
        if let duplicate = reviewed[key] {
          guard duplicate.value == v.value, duplicate.gain == v.gain, duplicate.cost == v.cost,
            duplicate.pending == v.pending else {
            throw LedgerError.invalid("\(asset.name) 在所选截图中有不同金额，请只保留一项")
          }
          duplicates += 1
          continue
        }
        reviewed[key] = v
        let previous = next.valuations.filter { $0.asset == asset.id && $0.date.hasPrefix(month + "-") }
        if v.note.isEmpty { v.note = previous.max { $0.date < $1.date }?.userNote ?? "" }
        let unchanged = previous.count == 1 && previous[0].date == v.date && previous[0].source == v.source
          && previous[0].value == v.value && previous[0].gain == v.gain && previous[0].cost == v.cost
          && previous[0].pending == v.pending
        if unchanged { duplicates += 1; continue }
        next.valuations.removeAll { $0.asset == asset.id && $0.date.hasPrefix(month + "-") }
        next.confirmations.removeAll { $0.asset == asset.id && $0.month == month }
        next.put(v)
        added += 1
        continue
      }
      if let existing = next.valuations.first(where: { $0.asset == asset.id && $0.date == v.date })
      {
        guard existing.value == v.value, existing.gain == v.gain, existing.cost == v.cost,
          existing.pending == v.pending
        else { throw LedgerError.invalid("\(asset.name) 已有同日记录且金额不同，请取消该行，或在持仓页核对更新") }
        duplicates += 1
      } else {
        next.put(v)
        added += 1
      }
    }
    try next.validate()
    self = next
    return (added, duplicates)
  }
}
