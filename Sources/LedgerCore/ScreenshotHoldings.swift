import Foundation

/// Each distinct screenshot supplies an independent fund holding within a month.
public struct ScreenshotHolding: Codable, Hashable {
  public var source: String
  public var date: String
  public var value: Int64
  public var cost: Int64?
  public var gain: Int64?
  public var pending: Int64?
  public init(_ value: Valuation, source: String) {
    self.source = source; date = value.date; self.value = value.value
    cost = value.cost; gain = value.gain; pending = value.pending
  }
  public var holdingCost: Int64? { cost ?? Money.holdingPrincipal(value: value, gain: gain) }
}

extension Valuation {
  public var fundScreenshotHoldings: [ScreenshotHolding] {
    screenshotHoldings ?? source.map { [ScreenshotHolding(self, source: $0)] } ?? []
  }
  static func combining(_ holdings: [ScreenshotHolding], asset: UUID, id: UUID = UUID(), note: String = "") throws -> Valuation {
    guard !holdings.isEmpty else { throw LedgerError.invalid("没有可累计的截图持仓") }
    func sum(_ amounts: [Int64]) throws -> Int64 {
      var total: Int64 = 0
      var magnitude: Int64 = 0
      for amount in amounts {
        guard (-100_000_000_000_000...100_000_000_000_000).contains(amount) else {
          throw LedgerError.invalid("截图金额超出支持范围")
        }
        magnitude += abs(amount)
        guard magnitude <= 100_000_000_000_000 else {
          throw LedgerError.invalid("截图持仓合计超出支持范围")
        }
        let (next, overflow) = total.addingReportingOverflow(amount)
        guard !overflow, (-100_000_000_000_000...100_000_000_000_000).contains(next) else {
          throw LedgerError.invalid("截图持仓合计超出支持范围")
        }
        total = next
      }
      return total
    }
    let sorted = holdings.sorted { $0.source < $1.source }
    let costs = sorted.compactMap(\.holdingCost)
    let gains = sorted.compactMap(\.gain)
    let costTotal = try sum(costs)
    let gainTotal = try sum(gains)
    var result = Valuation(id: id, asset: asset, date: sorted.map(\.date).max()!,
      value: try sum(sorted.map(\.value)),
      cost: costs.count == sorted.count ? costTotal : nil,
      gain: gains.count == sorted.count ? gainTotal : nil,
      pending: sorted.contains { $0.pending != nil } ? try sum(sorted.map { $0.pending ?? 0 }) : nil,
      source: sorted.count == 1 ? sorted[0].source : nil, note: note)
    result.screenshotHoldings = sorted
    return result
  }
}

extension Ledger {
  /// Distinct originals add holdings; reimporting an original updates its contribution.
  /// Duplicate rows within one original are still validated rather than summed.
  public mutating func applyFundScreenshots(_ records: [ImportRecord]) throws -> (added: Int, duplicates: Int) {
    var next = self
    var seen: [String: ScreenshotHolding] = [:]
    var added = 0; var duplicates = 0
    for record in records {
      guard record.asset.kind == .fund, let source = record.valuation.source else {
        throw LedgerError.invalid("基金截图来源无效")
      }
      var asset = record.asset
      if var existing = try next.matchingAsset(asset) {
        if existing.code.isEmpty, !asset.code.isEmpty {
          existing.code = asset.code
          if let index = next.assets.firstIndex(where: { $0.id == existing.id }) { next.assets[index] = existing }
        }
        asset = existing
      } else { next.assets.append(asset) }
      let incoming = ScreenshotHolding(record.valuation, source: source)
      let month = String(incoming.date.prefix(7))
      let key = "\(asset.id)|\(month)|\(source)"
      if let previous = seen[key] {
        guard previous == incoming else { throw LedgerError.invalid("\(asset.name) 在同一张截图中有不同金额，请核对") }
        duplicates += 1; continue
      }
      seen[key] = incoming
      let previous = next.valuation(asset.id, in: month, on: Day.monthEnd(month))
      var holdings = previous?.fundScreenshotHoldings ?? []
      if holdings.contains(incoming) { duplicates += 1; continue }
      holdings.removeAll { $0.source == source }; holdings.append(incoming)
      let combined = try Valuation.combining(holdings, asset: asset.id,
        note: record.valuation.userNote.isEmpty ? previous?.userNote ?? "" : record.valuation.userNote)
      next.valuations.removeAll { $0.asset == asset.id && $0.date.hasPrefix(month + "-") }
      next.confirmations.removeAll { $0.asset == asset.id && $0.month == month }
      next.put(combined); added += 1
    }
    try next.validate()
    self = next
    return (added, duplicates)
  }
}
