import Foundation

/// An image belongs to the valuation month and book, independently of its upload date.
public struct AssetScreenshot: Codable, Identifiable, Hashable {
  public var owner: UUID
  public var month: String
  public var source: String
  public var date: String
  public var account: String
  public var note: String
  public var id: String { "\(owner)|\(month)|\(source)" }
  public init(owner: UUID, date: String, source: String, account: String, note: String = "") {
    self.owner = owner; self.month = String(date.prefix(7)); self.date = date
    self.source = source; self.account = account; self.note = note
  }
}

extension Ledger {
  /// Include images imported before monthly image management was introduced.
  public func screenshots(owner: UUID, month: String) -> [AssetScreenshot] {
    var result = (assetScreenshots ?? []).filter { $0.owner == owner && $0.month == month }
    let owned = assets.filter { $0.owner == owner }
    let ids = Set(owned.map(\.id))
    for value in valuations.filter({ ids.contains($0.asset) && $0.date.hasPrefix(month + "-") }).sorted(by: { $0.date > $1.date }) {
      for holding in value.screenshotHoldings ?? [] where !result.contains(where: { $0.source == holding.source }) {
        result.append(AssetScreenshot(owner: owner, date: holding.date, source: holding.source,
          account: owned.first { $0.id == value.asset }?.account ?? ""))
      }
      guard let source = value.source, !result.contains(where: { $0.source == source }) else { continue }
      result.append(AssetScreenshot(owner: owner, date: value.date, source: source,
        account: owned.first { $0.id == value.asset }?.account ?? ""))
    }
    // A merged pension snapshot can contain several screenshot pages.
    for snapshot in (pensionSnapshots ?? []).filter({ ids.contains($0.asset) && $0.date.hasPrefix(month + "-") }) {
      for source in snapshot.imageSources where !result.contains(where: { $0.source == source }) {
        result.append(AssetScreenshot(owner: owner, date: snapshot.date, source: source,
          account: owned.first { $0.id == snapshot.asset }?.account ?? ""))
      }
    }
    return result.sorted { $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date }
  }
  public mutating func registerScreenshot(_ image: AssetScreenshot) {
    var records = assetScreenshots ?? []
    var updated = image
    if let old = records.first(where: { $0.id == image.id }) { updated.note = old.note }
    records.removeAll { $0.id == image.id }
    records.append(updated)
    assetScreenshots = records
  }
  public func screenshotValuations(_ image: AssetScreenshot) -> [Valuation] {
    let ids = Set(assets.filter { $0.owner == image.owner }.map(\.id))
    let pensionValues = Set((pensionSnapshots ?? []).filter {
      ids.contains($0.asset) && $0.date.hasPrefix(image.month + "-") && $0.imageSources.contains(image.source)
    }.flatMap { snapshot in
      valuations.filter { $0.asset == snapshot.asset && $0.date == snapshot.date && $0.source == snapshot.source }.map(\.id)
    })
    return valuations.filter {
      ids.contains($0.asset) && $0.date.hasPrefix(image.month + "-")
        && ($0.source == image.source || ($0.screenshotHoldings ?? []).contains { $0.source == image.source } || pensionValues.contains($0.id))
    }
  }
  /// Remove only values still supplied by this image. Newer images and other months stay intact.
  public mutating func removeScreenshot(_ image: AssetScreenshot) throws {
    let values = screenshotValuations(image)
    let valueIDs = Set(values.map(\.id))
    let affected = Set(values.map(\.asset))
    let ids = Set(assets.filter { $0.owner == image.owner }.map(\.id))
    let updatedValues = try valuations.compactMap { value -> Valuation? in
      guard valueIDs.contains(value.id) else { return value }
      if let holdings = value.screenshotHoldings {
        let remaining = holdings.filter { $0.source != image.source }
        guard !remaining.isEmpty else { return nil }
        return try Valuation.combining(remaining, asset: value.asset, id: value.id, note: value.userNote)
      }
      return nil
    }
    pensionSnapshots?.removeAll {
      ids.contains($0.asset) && $0.date.hasPrefix(image.month + "-") && $0.imageSources.contains(image.source)
    }
    valuations = updatedValues
    confirmations.removeAll { affected.contains($0.asset) && $0.month == image.month }
    assetScreenshots?.removeAll { $0.id == image.id }
    // Originals may also be referenced by other months or loan attachments.
  }
}
