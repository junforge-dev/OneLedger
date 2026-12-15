import Foundation
import XCTest
@testable import LedgerCore
@testable import OneLedger

final class ImportWorkspaceTests: XCTestCase {
  private func image(_ bytes: String, folder: URL, account: String = "支付宝") throws -> ReviewImage {
    let data = Data(bytes.utf8); let hash = LedgerBackup.hash(data)
    let url = folder.appendingPathComponent(hash + ".png"); try data.write(to: url)
    let row = ImportRow(name: "基金A", kind: .fund, category: "科技", value: 10000, gain: 1000,
      costCandidate: nil, pending: nil, source: hash, warnings: [])
    return ReviewImage(url: url, parsed: ParsedScreenshot(document: OCRDocument(hash: hash, boxes: []), rows: [row], platform: account, warnings: []))
  }
  @MainActor func testDraftRestoresEditedRowsNotesAndImagesAfterOriginalDisappears() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder); let owner = try XCTUnwrap(store.owner)
    let session = store.importSession(month: "2026-09")
    var picture = try image("draft", folder: folder); picture.note = "支付宝156"
    session.images = [picture]; session.selected = picture.id
    session.images[0].rows[0].amount = "200"; session.images[0].rows[0].category = "消费"
    XCTAssertTrue(session.issue.isEmpty, session.issue)
    let savedDraft = try ImportDraftStorage(folder: folder.appendingPathComponent("ImportDrafts"), owner: owner, month: "2026-09").load()
    XCTAssertNotNil(savedDraft)
    try FileManager.default.removeItem(at: picture.url)
    let reopened = LedgerStore(directory: folder); let restored = reopened.importSession(month: "2026-09")
    XCTAssertEqual(restored.images.first?.note, "支付宝156")
    XCTAssertEqual(restored.images.first?.rows.first?.amount, "200")
    XCTAssertEqual(restored.images.first?.rows.first?.category, "消费")
    XCTAssertFalse(restored.reviewed); XCTAssertEqual(restored.date.ledgerDay, "2026-09-30")
    XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(restored.images.first?.url.path)))
    XCTAssertTrue(reopened.importSession(month: "2026-08").images.isEmpty)
    try reopened.createBook("另一个账本")
    XCTAssertTrue(reopened.importSession(month: "2026-09").images.isEmpty)
    reopened.selectBook(owner); restored.discard()
    XCTAssertTrue(LedgerStore(directory: folder).importSession(month: "2026-09").images.isEmpty)
    XCTAssertTrue(reopened.ledger.valuations.isEmpty)
  }
  @MainActor func testPreviewIsReadOnlyAndFailedOriginalWriteRollsBackWholeBatch() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let store = LedgerStore(directory: folder); defer { try? FileManager.default.removeItem(at: folder) }
    let owner = try XCTUnwrap(store.owner)
    let first = try image("original A", folder: folder)
    let second = try image("original B", folder: folder, account: "招行")
    let preview = try store.prepareImport([first,second], owner: owner, date: "2026-09-30")
    XCTAssertEqual(preview.added, 2); XCTAssertTrue(store.ledger.valuations.isEmpty)
    XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("Originals").path))
    try Data("changed".utf8).write(to: second.url)
    XCTAssertThrowsError(try store.commitImport([first,second], owner: owner, date: "2026-09-30"))
    XCTAssertTrue(store.ledger.assets.isEmpty); XCTAssertTrue(store.ledger.sources.isEmpty)
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("Originals").path), [])
    _ = try store.commitImport([first], owner: owner, date: "2026-09-30")
    let saved = try XCTUnwrap(store.sourceURL(first.parsed.document.hash))
    XCTAssertTrue(FileManager.default.fileExists(atPath: saved.path))
    try Data("changed existing".utf8).write(to: first.url)
    XCTAssertThrowsError(try store.commitImport([first], owner: owner, date: "2026-08-31"))
    XCTAssertEqual(store.ledger.valuations.count, 1)
    XCTAssertTrue(FileManager.default.fileExists(atPath: saved.path))
  }
}

extension ImportWorkspaceTests {
  @MainActor func testScreenshotImportsLeaveAssetNotesEmptyAndKeepImageNotesSeparate() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let store = LedgerStore(directory: folder); defer { try? FileManager.default.removeItem(at: folder) }
    let owner = try XCTUnwrap(store.owner)
    var fund = try image("note fund", folder: folder)
    fund.rows[0].pending = 500
    var cash = try image("note cash", folder: folder)
    cash.rows[0].kind = .cash; cash.rows[0].pending = nil
    var pension = try image("note pension", folder: folder)
    pension.isPensionDetails = true; pension.pensionTotal = "100"; pension.pensionGain = "10"
    pension.note = "招行173"
    _ = try store.commitImport([fund, cash, pension], owner: owner, date: "2026-09-30")
    XCTAssertEqual(store.ledger.valuations.count, 3)
    XCTAssertTrue(store.ledger.valuations.allSatisfy { $0.note.isEmpty })
    XCTAssertEqual(store.ledger.valuations.first { $0.pending != nil }?.pending, 500)
    XCTAssertEqual(store.ledger.screenshots(owner: owner, month: "2026-09").first { $0.source == pension.parsed.document.hash }?.note, "招行173")
    XCTAssertEqual(LedgerStore(directory: folder).ledger.valuations.map(\.note), ["", "", ""])
  }

  @MainActor func testRemovingMonthlyRecordsPreservesOriginalsHistoryFlowsAndOtherBooks() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let store = LedgerStore(directory: folder); defer { try? FileManager.default.removeItem(at: folder) }
    let owner = try XCTUnwrap(store.owner); let picture = try image("month delete", folder: folder)
    _ = try store.commitImport([picture], owner: owner, date: "2026-08-31")
    _ = try store.commitImport([picture], owner: owner, date: "2026-09-30")
    let asset = try XCTUnwrap(store.assets.first)
    try store.performUpdate { $0.flows.append(InvestmentFlow(asset: asset.id, date: "2026-09-10", kind: .buy, amount: 1000)) }
    try store.removeMonthlyAsset(asset.id, month: "2026-09")
    XCTAssertNil(store.ledger.valuation(asset.id, in: "2026-09"))
    XCTAssertEqual(store.ledger.valuation(asset.id, in: "2026-08")?.value, 10000)
    XCTAssertEqual(store.ledger.flows.count, 1); XCTAssertEqual(store.ledger.assets.count, 1)
    XCTAssertEqual(store.ledger.screenshots(owner: owner, month: "2026-09").count, 1)
    try LedgerBackup.capture(store.ledger, folder: folder).validate()
    try store.createBook("他人")
    XCTAssertThrowsError(try store.removeMonthlyAsset(asset.id, month: "2026-08"))
    XCTAssertEqual(store.ledger.valuation(asset.id, in: "2026-08")?.value, 10000)
  }
}
