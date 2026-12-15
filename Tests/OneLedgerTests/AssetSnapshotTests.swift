import XCTest
@testable import LedgerCore
@testable import OneLedger

final class AssetSnapshotTests: XCTestCase {
  @MainActor func testMonthIndexUpdatesAfterEditingDeletingRestoringAndSwitchingMonth() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let asset = Asset(owner: try XCTUnwrap(store.owner), account: "测试银行", name: "现金", kind: .cash)
    store.currentDay = "2026-10-03"; store.assetMonth = "2026-10"
    try store.performUpdate { ledger in
      ledger.assets = [asset]
      ledger.put(Valuation(asset: asset.id, date: "2026-09-30", value: 10000))
      ledger.put(Valuation(asset: asset.id, date: "2026-10-01", value: 20000))
      ledger.put(Valuation(asset: asset.id, date: "2026-10-10", value: 30000))
    }
    XCTAssertEqual(store.assetValue(asset.id)?.value, 20000)
    XCTAssertEqual(store.assetValue(asset.id)?.value, 20000) // Reuse the same month index.
    store.currentDay = "2026-10-11"
    XCTAssertEqual(store.assetValue(asset.id)?.value, 30000)
    let backup = store.ledger
    try store.performUpdate { $0.put(Valuation(asset: asset.id, date: "2026-10-10", value: 40000)) }
    XCTAssertEqual(store.assetValue(asset.id)?.value, 40000)
    store.ledger = backup
    XCTAssertEqual(store.assetValue(asset.id)?.value, 30000)
    store.assetMonth = "2026-09"
    XCTAssertEqual(store.assetValue(asset.id)?.value, 10000)
    store.assetMonth = "2026-11"
    XCTAssertNil(store.assetValue(asset.id))
    store.assetMonth = "2026-10"
    try store.removeMonthlyAsset(asset.id, month: "2026-10")
    XCTAssertNil(store.assetValue(asset.id))
    store.assetMonth = "2026-09"
    XCTAssertEqual(store.assetValue(asset.id)?.value, 10000)
  }
}
