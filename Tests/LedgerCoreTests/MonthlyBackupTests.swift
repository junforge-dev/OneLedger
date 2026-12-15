import Foundation
import XCTest
@testable import LedgerCore

final class MonthlyBackupTests: XCTestCase {
  func testMonthlyCopiesPreserveHistoryAndOriginalsWithoutOverwriting() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let bytes = Data("original screenshot".utf8), id = LedgerBackup.hash(bytes)
    var ledger = Ledger()
    ledger.sources = [ImportSource(id: id, file: id + ".png", rawText: "")]
    let asset = Asset(owner: ledger.people[0].id, account: "银行", name: "现金", kind: .cash)
    ledger.assets = [asset]
    ledger.put(Valuation(asset: asset.id, date: "2026-09-01", value: 10000))
    ledger.put(Valuation(asset: asset.id, date: "2026-10-01", value: 20000))
    let backup = LedgerBackup(ledger: ledger, images: [id + ".png": bytes])
    let first = try MonthlyBackup.write(backup, to: root, day: "2026-10-26")
    let original = try Data(contentsOf: first)
    let second = try MonthlyBackup.write(backup, to: root, day: "2026-10-26")
    XCTAssertNotEqual(first, second)
    XCTAssertEqual(first.deletingLastPathComponent().lastPathComponent, "2026-10")
    XCTAssertEqual(try Data(contentsOf: first), original)
    let restored = try LedgerBackup.read(from: second)
    XCTAssertEqual(restored.ledger.valuations.map(\.value).sorted(), [10000, 20000])
    XCTAssertEqual(restored.images[id + ".png"], bytes)
    let november = try MonthlyBackup.write(backup, to: root, day: "2026-11-01")
    XCTAssertEqual(november.deletingLastPathComponent().lastPathComponent, "2026-11")
  }

  func testUnavailableDriveAndInvalidDateDoNotCreateFakeCloudFolder() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let backup = LedgerBackup(ledger: Ledger(), images: [:])
    XCTAssertThrowsError(try MonthlyBackup.write(backup, to: root, day: "2026-10-26"))
    XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    for day in ["../escape", "2026-13-01", "2026-02-30"] {
      XCTAssertThrowsError(try MonthlyBackup.write(backup, to: root, day: day))
    }
    XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
  }

  func testInvalidBackupDoesNotLeaveAnArchive() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let invalid = LedgerBackup(ledger: Ledger(), images: ["unlinked.png": Data()])
    XCTAssertThrowsError(try MonthlyBackup.write(invalid, to: root, day: "2026-10-26"))
    XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
  }
}
