import Foundation
import LedgerCore

@MainActor final class AssetSnapshotCache {
  private var entry: MonthlyValuationIndex?
  func value(valuations: [Valuation], month: String, on date: String) -> MonthlyValuationIndex {
    if let entry, entry.month == month, entry.date == date { return entry }
    let result = MonthlyValuationIndex(valuations: valuations, month: month, on: date)
    entry = result
    return result
  }
  private var reported: (date: String, values: [UUID: Valuation])?
  func report(ledger: Ledger, on date: String) -> [UUID: Valuation] {
    if let reported, reported.date == date { return reported.values }
    let values = ledger.reportedAssetValues(on: date)
    reported = (date, values)
    return values
  }
  private var review: (owner: UUID?, value: BalanceReview)?
  func balances(ledger: Ledger, owner: UUID?, on date: String) -> BalanceReview {
    if let review, review.owner == owner, review.value.date == date { return review.value }
    let result = ledger.balanceReview(owner: owner, on: date)
    review = (owner, result)
    return result
  }
  func invalidate() { entry = nil; reported = nil; review = nil }
}

extension LedgerStore {
  var monthlyAssetSnapshot: MonthlyValuationIndex {
    // Read the observable collection before using the ignored cache so edits
    // invalidate consumers even when they no longer scan the collection.
    assetCache.value(valuations: ledger.valuations, month: assetMonth, on: assetDate)
  }
}

extension LedgerStore {
  func balanceReview(owner: UUID?) -> BalanceReview {
    assetCache.balances(ledger: ledger, owner: owner, on: assetDate)
  }

  var reportedValues: [UUID: Valuation] {
    assetCache.report(ledger: ledger, on: assetDate)
  }

  /// Presentation only. Editors, deletion and screenshot imports still use monthlyAssetSnapshot.
  func displaySnapshot(for kind: AssetKind) -> MonthlyValuationIndex {
    let actual = monthlyAssetSnapshot
    guard kind != .debt else { return actual }
    let scoped = assets.filter { $0.kind == kind }
    guard !scoped.contains(where: { actual.values[$0.id] != nil }) else { return actual }
    let report = reportedValues
    let carried = scoped.compactMap { report[$0.id] }
    guard let first = carried.first else { return actual }
    let month = String(first.date.prefix(7))
    guard month < assetMonth else { return actual }
    return MonthlyValuationIndex(valuations: carried, month: month, on: assetDate)
  }
}
