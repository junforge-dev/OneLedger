import Foundation
import XCTest
@testable import LedgerCore
@testable import OneLedger

final class MonthlyScreenshotTests: XCTestCase {
  private func directory() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }
  private func image(_ bytes: String, value: Int64, folder: URL, pension: Bool = false) throws -> ReviewImage {
    let data = Data(bytes.utf8)
    let hash = LedgerBackup.hash(data)
    let url = folder.appendingPathComponent(hash + ".png")
    try data.write(to: url)
    let row = ImportRow(name: "测试基金A", kind: .fund, category: "科技", value: value,
      gain: 100, costCandidate: nil, pending: nil, source: hash, warnings: [])
    let parsed = ParsedScreenshot(document: OCRDocument(hash: hash, boxes: []), rows: [row], platform: "支付宝", warnings: [])
    var image = ReviewImage(url: url, parsed: parsed)
    if pension {
      image.isPensionDetails = true; image.pensionTotal = "300"; image.pensionGain = "10"
    }
    return image
  }
  @MainActor func testOctoberImportSkippedNovemberAndPartialDecemberAfterReopen() async throws {
    let folder = directory(); defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    store.currentDay = "2026-12-13"
    let owner = try XCTUnwrap(store.owner)
    let first = try image("october-a", value: 10000, folder: folder)
    var second = try image("october-b", value: 20000, folder: folder)
    second.rows[0].name = "测试基金B"
    let updated = try image("december-a", value: 15000, folder: folder)
    store.assetMonth = "2026-10"
    _ = try store.commitImport([first, second], owner: owner, date: "2026-10-01")
    for month in ["2026-11", "2026-12"] {
      store.assetMonth = month
      XCTAssertEqual(store.totals.funds, 30000)
      XCTAssertTrue(store.monthlyAssetSnapshot.values.isEmpty)
      XCTAssertEqual(store.displaySnapshot(for: .fund).values.count, 2)
    }
    _ = try store.commitImport([updated], owner: owner, date: "2026-12-01")
    XCTAssertEqual(store.displaySnapshot(for: .fund).values.count, 1)
    XCTAssertEqual(store.totals.funds, 15000)
    let restored = LedgerStore(directory: folder)
    restored.currentDay = store.currentDay
    for (month, total, count) in [("2026-12", 15000, 1), ("2026-11", 30000, 0), ("2026-10", 30000, 2)] {
      restored.assetMonth = month
      XCTAssertEqual(restored.totals.funds, Int64(total))
      XCTAssertEqual(restored.monthlyAssetSnapshot.values.count, count)
      XCTAssertEqual(restored.ledger.screenshots(owner: owner, month: month).count, count)
      let displayed = restored.displaySnapshot(for: .fund).values.values
      XCTAssertEqual(displayed.reduce(Int64(0)) { $0 + $1.value }, Int64(total))
      XCTAssertTrue(displayed.allSatisfy { $0.date.hasPrefix(month == "2026-11" ? "2026-10" : month) })
    }
    try LedgerBackup.capture(restored.ledger, folder: folder).validate()
  }

  @MainActor func testPensionSkipsNovemberAndUsesOnlyNewDecemberSnapshot() async throws {
    let folder = directory(); defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    store.currentDay = "2026-12-13"
    let owner = try XCTUnwrap(store.owner)
    let first = try image("october-pension", value: 30000, folder: folder, pension: true)
    var updated = try image("december-pension", value: 45000, folder: folder, pension: true)
    updated.pensionTotal = "450"
    _ = try store.commitImport([first], owner: owner, date: "2026-10-01")
    store.assetMonth = "2026-12"
    XCTAssertEqual(store.totals.pension, 30000)
    _ = try store.commitImport([updated], owner: owner, date: "2026-12-01")
    XCTAssertEqual(store.totals.pension, 45000)
    store.assetMonth = "2026-11"
    XCTAssertEqual(store.totals.pension, 30000)
    XCTAssertTrue(store.monthlyAssetSnapshot.values.isEmpty)
    XCTAssertEqual(store.ledger.pensionSnapshots?.count, 2)
    XCTAssertTrue(store.ledger.screenshots(owner: owner, month: "2026-11").isEmpty)
  }

  @MainActor func testSameMonthUpdateDeleteAndReuploadPreserveOtherMonthsAndNotes() async throws {
    let folder = directory(); defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let owner = try XCTUnwrap(store.owner)
    let first = try image("first", value: 10000, folder: folder)
    let newer = try image("newer", value: 20000, folder: folder)
    _ = try store.commitImport([first], owner: owner, date: "2026-08-31")
    _ = try store.commitImport([first], owner: owner, date: "2026-09-30")
    let old = try XCTUnwrap(store.ledger.screenshots(owner: owner, month: "2026-09").first)
    try store.saveScreenshotNote(old, note: "支付宝156")
    // A distinct screenshot adds an independent account contribution, even with an earlier date.
    _ = try store.commitImport([newer], owner: owner, date: "2026-09-10")
    XCTAssertEqual(store.ledger.valuations.filter { $0.date.hasPrefix("2026-09") }.count, 1)
    XCTAssertEqual(store.ledger.valuations.first { $0.date.hasPrefix("2026-09") }?.value, 30000)
    XCTAssertEqual(store.ledger.screenshots(owner: owner, month: "2026-09").count, 2)
    XCTAssertEqual(store.ledger.screenshots(owner: owner, month: "2026-09").first { $0.id == old.id }?.note, "支付宝156")
    try store.deleteScreenshot(old)
    XCTAssertEqual(store.ledger.valuations.first { $0.date.hasPrefix("2026-09") }?.value, 20000)
    let current = try XCTUnwrap(store.ledger.screenshots(owner: owner, month: "2026-09").first)
    try store.deleteScreenshot(current)
    XCTAssertTrue(store.ledger.screenshots(owner: owner, month: "2026-09").isEmpty)
    XCTAssertEqual(store.ledger.valuations.map(\.date), ["2026-08-31"])
    XCTAssertEqual(store.ledger.screenshots(owner: owner, month: "2026-08").count, 1)
    _ = try store.commitImport([newer], owner: owner, date: "2026-09-30")
    XCTAssertEqual(store.ledger.valuations.count, 2)
    let restored = LedgerStore(directory: folder)
    XCTAssertEqual(restored.ledger.screenshots(owner: owner, month: "2026-09").count, 1)
    XCTAssertThrowsError(try store.saveScreenshotNote(old, note: "不能恢复已删除截图"))
    try LedgerBackup.capture(restored.ledger, folder: folder).validate()
  }
  @MainActor func testNotesBackupMonthAndBookIsolationWithSameOriginal() async throws {
    let folder = directory(); defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let firstOwner = try XCTUnwrap(store.owner)
    let image = try image("same original", value: 10000, folder: folder)
    _ = try store.commitImport([image], owner: firstOwner, date: "2026-08-31")
    _ = try store.commitImport([image], owner: firstOwner, date: "2026-09-30")
    let september = try XCTUnwrap(store.ledger.screenshots(owner: firstOwner, month: "2026-09").first)
    try store.saveScreenshotNote(september, note: "支付宝173")
    try store.createBook("另一个账本")
    let secondOwner = try XCTUnwrap(store.owner)
    _ = try store.commitImport([image], owner: secondOwner, date: "2026-09-30")
    XCTAssertThrowsError(try store.deleteScreenshot(september))
    store.selectBook(firstOwner)
    let archive = folder.appendingPathComponent("screenshots.oneledger")
    try store.backup(to: archive)
    let backup = try LedgerBackup.read(from: archive)
    XCTAssertEqual(backup.ledger.screenshots(owner: firstOwner, month: "2026-09").first?.note, "支付宝173")
    try store.deleteScreenshot(september)
    XCTAssertEqual(store.ledger.screenshots(owner: secondOwner, month: "2026-09").count, 1)
    XCTAssertEqual(store.ledger.screenshots(owner: firstOwner, month: "2026-08").count, 1)
    try store.restore(from: archive)
    XCTAssertEqual(store.ledger.screenshots(owner: firstOwner, month: "2026-09").first?.note, "支付宝173")
  }
  @MainActor func testLegacyScreenshotDiscoveryAndBackwardCompatibleDecode() async throws {
    let folder = directory(); defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let owner = try XCTUnwrap(store.owner)
    let image = try image("legacy", value: 10000, folder: folder)
    _ = try store.commitImport([image], owner: owner, date: "2026-09-30")
    var legacy = store.ledger
    legacy.assetScreenshots = nil
    legacy.valuations[0].screenshotHoldings = nil
    var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as? [String: Any])
    json.removeValue(forKey: "assetScreenshots")
    let decoded = try JSONDecoder().decode(Ledger.self, from: JSONSerialization.data(withJSONObject: json))
    XCTAssertEqual(decoded.screenshots(owner: owner, month: "2026-09").count, 1)
    try store.performUpdate { $0 = decoded }
    let old = try XCTUnwrap(store.ledger.screenshots(owner: owner, month: "2026-09").first)
    let replacement = try self.image("replacement", value: 20000, folder: folder)
    _ = try store.commitImport([replacement], owner: owner, date: "2026-09-30")
    XCTAssertEqual(store.ledger.screenshots(owner: owner, month: "2026-09").count, 2)
    try store.deleteScreenshot(old)
    XCTAssertEqual(store.ledger.valuations.first?.value, 20000)
  }
  @MainActor func testDistinctScreenshotBatchAccumulatesAndMonthDraftsAreSeparate() async throws {
    let folder = directory(); defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let owner = try XCTUnwrap(store.owner)
    let first = try image("one", value: 10000, folder: folder)
    let second = try image("two", value: 20000, folder: folder)
    _ = try store.commitImport([first,second], owner: owner, date: "2026-09-30")
    XCTAssertEqual(store.ledger.valuations.first?.value, 30000)
    XCTAssertEqual(store.ledger.valuations.first?.screenshotHoldings?.count, 2)
    XCTAssertEqual(store.ledger.sources.count, 2)
    XCTAssertEqual(store.ledger.screenshots(owner: owner, month: "2026-09").count, 2)
    let september = store.importSession(month: "2026-09")
    september.images = [first]
    let august = store.importSession(month: "2026-08")
    XCTAssertTrue(august.images.isEmpty)
    XCTAssertEqual(august.date.ledgerDay, "2026-08-31")
    XCTAssertTrue(store.importSession(month: "2026-09") === september)
    XCTAssertEqual(store.assetMonth, String(Day.today.prefix(7)))
  }
  @MainActor func testMultiplePensionPagesRemainVisibleAndDeleteMergedValue() async throws {
    let folder = directory(); defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let owner = try XCTUnwrap(store.owner)
    let first = try image("pension first", value: 10000, folder: folder, pension: true)
    var second = try image("pension second", value: 20000, folder: folder, pension: true)
    second.rows[0].name = "测试基金B"
    _ = try store.commitImport([first, second], owner: owner, date: "2026-09-30")
    XCTAssertEqual(store.ledger.pensionSnapshots?.first?.imageSources.count, 2)
    XCTAssertEqual(store.ledger.screenshots(owner: owner, month: "2026-09").count, 2)
    let page = try XCTUnwrap(store.ledger.screenshots(owner: owner, month: "2026-09").first { $0.source == second.parsed.document.hash })
    XCTAssertEqual(store.ledger.screenshotValuations(page).count, 1)
    try store.deleteScreenshot(page)
    XCTAssertTrue(store.ledger.valuations.isEmpty)
    XCTAssertTrue(store.ledger.pensionSnapshots?.isEmpty ?? false)
    XCTAssertEqual(store.ledger.screenshots(owner: owner, month: "2026-09").count, 1)
    _ = try store.commitImport([first], owner: owner, date: "2026-09-30")
    XCTAssertEqual(store.ledger.pensionSnapshots?.first?.holdings.count, 1)
  }
  @MainActor func testSelectedMonthReadsHistoricalAmountsAndDefaultEntryDates() async throws {
    let folder = directory(); defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let image = try image("amount", value: 10000, folder: folder)
    let owner = try XCTUnwrap(store.owner)
    _ = try store.commitImport([image], owner: owner, date: "2026-08-31")
    var updated = image; updated.rows[0].amount = "200"
    _ = try store.commitImport([updated], owner: owner, date: "2026-09-30")
    let asset = try XCTUnwrap(store.assets.first)
    store.assetMonth = "2026-08"
    XCTAssertEqual(store.assetValue(asset.id)?.value, 10000)
    XCTAssertEqual(store.totals.funds, 10000)
    XCTAssertEqual(store.assetDate, "2026-08-31")
    store.assetMonth = "2026-09"
    XCTAssertEqual(store.assetValue(asset.id)?.value, 20000)
    store.assetMonth = "2026-07"
    XCTAssertNil(store.assetValue(asset.id))
    XCTAssertEqual(store.totals.funds, 0)
  }
}


extension MonthlyScreenshotTests {
  @MainActor func testManualCashUpdateDetachesImageAndOlderMonthCanUseKnownAccount() async throws {
    let folder = directory(); defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let owner = try XCTUnwrap(store.owner)
    var image = try image("cash", value: 10000, folder: folder)
    image.rows[0].kind = .cash; image.rows[0].name = "余额"
    _ = try store.commitImport([image], owner: owner, date: "2026-09-30")
    let asset = try XCTUnwrap(store.assets.first)
    var entry = CashBalanceEntry(asset: asset, valuation: store.ledger.latest(asset.id))
    entry.amount = "200"
    _ = try store.saveCashBalances([entry], date: "2026-09-30", owner: owner)
    let source = try XCTUnwrap(store.ledger.screenshots(owner: owner, month: "2026-09").first)
    try store.deleteScreenshot(source)
    XCTAssertEqual(store.ledger.latest(asset.id)?.value, 20000)
    XCTAssertNil(store.ledger.latest(asset.id)?.source)
    var older = CashBalanceEntry(); older.account = "支付宝"; older.name = "余额"; older.amount = "50"
    _ = try store.saveCashBalances([older], date: "2026-08-31", owner: owner)
    XCTAssertEqual(store.assets.count, 1)
    XCTAssertEqual(store.ledger.latest(asset.id, on: "2026-08-31")?.value, 5000)
  }
  @MainActor func testDeletingPensionImagePreservesLaterManualAccountCorrection() async throws {
    let folder = directory(); defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let owner = try XCTUnwrap(store.owner)
    let image = try image("pension", value: 10000, folder: folder, pension: true)
    _ = try store.commitImport([image], owner: owner, date: "2026-09-30")
    let asset = try XCTUnwrap(store.assets.first)
    try store.performUpdate { $0.put(Valuation(asset: asset.id, date: "2026-09-30", value: 40000)) }
    let source = try XCTUnwrap(store.ledger.screenshots(owner: owner, month: "2026-09").first)
    XCTAssertTrue(store.ledger.screenshotValuations(source).isEmpty)
    try store.deleteScreenshot(source)
    XCTAssertEqual(store.ledger.latest(asset.id)?.value, 40000)
    XCTAssertTrue(store.ledger.pensionSnapshots?.isEmpty ?? false)
  }
}

extension MonthlyScreenshotTests {
  @MainActor func testBatchScreenshotDeletionPreservesOtherMonthsBooksAndUnselectedImages() async throws {
    let folder = directory(); defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let owner = try XCTUnwrap(store.owner)
    var first = try image("batch A", value: 10000, folder: folder); first.account = "A"
    var second = try image("batch B", value: 20000, folder: folder); second.account = "B"
    var third = try image("batch C", value: 30000, folder: folder); third.account = "C"
    _ = try store.commitImport([first], owner: owner, date: "2026-08-31")
    _ = try store.commitImport([first, second, third], owner: owner, date: "2026-09-30")
    let selected = store.ledger.screenshots(owner: owner, month: "2026-09").filter { $0.account != "C" }
    try store.createBook("其他账本"); let outsider = try XCTUnwrap(store.owner)
    _ = try store.commitImport([first], owner: outsider, date: "2026-09-30")
    store.selectBook(owner)
    try store.deleteScreenshots(selected)
    XCTAssertEqual(store.ledger.screenshots(owner: owner, month: "2026-09").map(\.account), ["C"])
    XCTAssertEqual(store.ledger.screenshots(owner: owner, month: "2026-08").count, 1)
    XCTAssertEqual(store.ledger.screenshots(owner: outsider, month: "2026-09").count, 1)
    let reopened = LedgerStore(directory: folder)
    XCTAssertEqual(reopened.ledger.totals(owner: owner, on: "2026-09-30").funds, 30000)
    XCTAssertEqual(reopened.ledger.totals(owner: owner, on: "2026-08-31").funds, 10000)
    XCTAssertEqual(reopened.ledger.totals(owner: outsider, on: "2026-09-30").funds, 10000)
    let remaining = reopened.ledger.screenshots(owner: owner, month: "2026-09")
    try reopened.deleteScreenshots(remaining)
    XCTAssertTrue(reopened.ledger.screenshots(owner: owner, month: "2026-09").isEmpty)
    XCTAssertEqual(reopened.ledger.totals(owner: owner, on: "2026-09-30").funds, 10000)
    XCTAssertEqual(reopened.ledger.totals(owner: owner, on: "2026-08-31").funds, 10000)
  }
  @MainActor func testInvalidBatchSelectionDoesNotPartiallyDeleteImages() async throws {
    let folder = directory(); defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder); let owner = try XCTUnwrap(store.owner)
    let first = try image("selected A", value: 10000, folder: folder)
    var second = try image("selected B", value: 20000, folder: folder); second.account = "B"
    _ = try store.commitImport([first], owner: owner, date: "2026-08-31")
    _ = try store.commitImport([first, second], owner: owner, date: "2026-09-30")
    let august = try XCTUnwrap(store.ledger.screenshots(owner: owner, month: "2026-08").first)
    let september = store.ledger.screenshots(owner: owner, month: "2026-09")
    XCTAssertThrowsError(try store.deleteScreenshots([august, september[0]]))
    XCTAssertThrowsError(try store.deleteScreenshots([september[0], september[0]]))
    XCTAssertThrowsError(try store.deleteScreenshots([]))
    XCTAssertEqual(store.ledger.valuations.count, 3)
    try store.deleteScreenshot(september[0])
    XCTAssertThrowsError(try store.deleteScreenshots(september))
    XCTAssertEqual(store.ledger.screenshots(owner: owner, month: "2026-09").count, 1)
    XCTAssertEqual(store.ledger.valuations.count, 2)
  }
  @MainActor func testRemovingCurrentMonthFallsBackForReportingOnly() async throws {
    let folder = directory(); defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder); let owner = try XCTUnwrap(store.owner)
    let image = try image("monthly amounts", value: 10000, folder: folder)
    _ = try store.commitImport([image], owner: owner, date: "2026-08-31")
    store.assetMonth = "2026-09"
    let asset = try XCTUnwrap(store.assets.first)
    XCTAssertNil(store.assetValue(asset.id))
    XCTAssertEqual(store.totals.assets, 10000)
    _ = try store.commitImport([image], owner: owner, date: "2026-09-30")
    XCTAssertEqual(store.assetValue(asset.id)?.value, 10000)
    try store.deleteScreenshots(store.ledger.screenshots(owner: owner, month: "2026-09"))
    XCTAssertNil(store.assetValue(asset.id))
    XCTAssertEqual(store.totals.assets, 10000)
    store.assetMonth = "2026-08"
    XCTAssertEqual(store.assetValue(asset.id)?.value, 10000)
    XCTAssertEqual(store.totals.assets, 10000)
  }
}

extension MonthlyScreenshotTests {
  @MainActor func testEqualAmountsRemindWithoutDiscardingSeparateHoldingsAndReimportIsIdempotent() throws {
    let folder = directory(); defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder); let owner = try XCTUnwrap(store.owner)
    let a = try image("account 156", value: 10000, folder: folder)
    var b = try image("account 173", value: 10000, folder: folder); b.rows[0].gain = "-2"
    let preview = try store.prepareImport([a, b], owner: owner, date: "2026-09-30")
    XCTAssertEqual(preview.reminders.count, 1)
    XCTAssertEqual(preview.ledger.valuations.first?.value, 20000)
    XCTAssertEqual(preview.ledger.valuations.first?.gain, -100)
    XCTAssertEqual(preview.ledger.valuations.first?.cost, 20100)
    XCTAssertTrue(store.ledger.valuations.isEmpty)
    _ = try store.commitImport([a, b], owner: owner, date: "2026-09-30")
    let again = try store.commitImport([a, b], owner: owner, date: "2026-09-30")
    XCTAssertEqual(again.added, 0); XCTAssertEqual(again.duplicates, 2)
    XCTAssertEqual(store.ledger.valuations.first?.value, 20000)
    var updated = a; updated.rows[0].amount = "150"
    _ = try store.commitImport([updated], owner: owner, date: "2026-09-30")
    XCTAssertEqual(store.ledger.valuations.first?.value, 25000)
    XCTAssertTrue(try store.prepareImport([updated], owner: owner, date: "2026-09-30").reminders.isEmpty)
    let reopened = LedgerStore(directory: folder)
    XCTAssertEqual(reopened.ledger.valuations.first?.screenshotHoldings?.count, 2)
    try LedgerBackup.capture(reopened.ledger, folder: folder).validate()
    let deleted = reopened.ledger.screenshots(owner: owner, month: "2026-09").filter { $0.source == a.parsed.document.hash }
    try reopened.deleteScreenshots(deleted)
    XCTAssertEqual(reopened.ledger.valuations.first?.value, 10000)
    XCTAssertEqual(reopened.ledger.valuations.first?.gain, -200)
    XCTAssertEqual(reopened.ledger.valuations.first?.source, b.parsed.document.hash)
  }
  @MainActor func testWithinOneImageConflictRemainsAtomicAndUnknownGainDoesNotBecomeZero() throws {
    let folder = directory(); defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder); let owner = try XCTUnwrap(store.owner)
    var a = try image("same image", value: 10000, folder: folder)
    var row = a.rows[0]; row.id = UUID(); row.amount = "200"; a.rows.append(row)
    XCTAssertThrowsError(try store.commitImport([a], owner: owner, date: "2026-09-30"))
    XCTAssertTrue(store.ledger.sources.isEmpty); XCTAssertTrue(store.ledger.valuations.isEmpty)
    a.rows.removeLast()
    var b = try image("other image", value: 20000, folder: folder); b.rows[0].gain = ""
    let preview = try store.prepareImport([a,b], owner: owner, date: "2026-09-30")
    XCTAssertTrue(preview.reminders.isEmpty)
    XCTAssertEqual(preview.ledger.valuations.first?.value, 30000)
    XCTAssertNil(preview.ledger.valuations.first?.gain)
    XCTAssertNil(preview.ledger.valuations.first?.holdingCost)
  }
  @MainActor func testRemovingDraftSelectionChoosesAdjacentImageAndKeepsStableBinding() throws {
    let folder = directory(); defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let session = ImportSession(owner: UUID())
    let a = try image("a", value: 10000, folder: folder)
    let b = try image("b", value: 20000, folder: folder)
    session.images = [a,b]; session.selected = a.id; session.reviewed = true
    session.removeImage(a.id)
    XCTAssertEqual(session.selected, b.id); XCTAssertFalse(session.reviewed)
    session.removeImage(b.id)
    XCTAssertNil(session.selected); XCTAssertTrue(session.images.isEmpty); XCTAssertTrue(session.status.isEmpty)
  }
}

extension MonthlyScreenshotTests {
  @MainActor func testAggregateValidationAndDeletingImagesPreserveManualCorrection() throws {
    let folder = directory(); defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder); let owner = try XCTUnwrap(store.owner)
    let a = try image("manual a", value: 10000, folder: folder)
    let b = try image("manual b", value: 20000, folder: folder)
    _ = try store.commitImport([a,b], owner: owner, date: "2026-09-30")
    var tampered = store.ledger; tampered.valuations[0].value += 1
    XCTAssertThrowsError(try tampered.validate())
    var corrupt = store.ledger; corrupt.valuations[0].screenshotHoldings?[0].gain = Int64.min
    XCTAssertThrowsError(try corrupt.validate())
    let asset = try XCTUnwrap(store.assets.first)
    try store.saveAssetInput(AssetInput(existing: asset.id, owner: owner, kind: .fund,
      account: asset.account, name: asset.name, amount: "500", gain: "20", date: "2026-09-30"), month: "2026-09")
    let originals = store.ledger.screenshots(owner: owner, month: "2026-09")
    XCTAssertEqual(originals.count, 2)
    try store.deleteScreenshots(originals)
    XCTAssertEqual(store.ledger.valuations.first?.value, 50000)
    XCTAssertNil(store.ledger.valuations.first?.screenshotHoldings)
    XCTAssertNil(store.ledger.valuations.first?.source)
    try LedgerBackup.capture(store.ledger, folder: folder).validate()
  }
}
