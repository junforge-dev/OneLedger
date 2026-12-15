import Foundation
import XCTest

@testable import LedgerCore

final class BackupTests: XCTestCase {
  private func fixture() -> LedgerBackup {
    let image = Data("Synthetic original image fixture".utf8)
    let hash = LedgerBackup.hash(image)
    var ledger = Ledger()
    let asset = Asset(owner: ledger.people[0].id, account: "测试", name: "基金 A", kind: .fund)
    ledger.assets = [asset]
    ledger.sources = [ImportSource(id: hash, file: hash + ".png", rawText: "Synthetic OCR")]
    ledger.put(Valuation(asset: asset.id, date: "2026-08-31", value: 123456, source: hash))
    return LedgerBackup(ledger: ledger, images: [hash + ".png": image])
  }
  func testRoundTripIncludesOriginalAndPreservesPreRestoreLedger() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let database = try Database(url: root.appendingPathComponent("ledger.sqlite"))
    var current = Ledger()
    current.people.append(Person(name: "原账本成员"))
    try database.save(current)
    let backup = fixture()
    let archiveURL = root.appendingPathComponent("portable.oneledger")
    try backup.write(to: archiveURL)
    let read = try LedgerBackup.read(from: archiveURL)
    let safety = try read.restore(to: database, current: current, folder: root)
    XCTAssertEqual(try database.load().totals(on: "2026-08-31").funds, 123456)
    XCTAssertEqual(try LedgerBackup.read(from: safety).ledger.people.count, 2)
    let captured = try LedgerBackup.capture(try database.load(), folder: root)
    XCTAssertEqual(captured.images, backup.images)
    XCTAssertEqual(captured.ledger.sources.first?.rawText, "Synthetic OCR")
  }
  func testCorruptOriginalRejectedBeforeLedgerChanges() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let database = try Database(url: root.appendingPathComponent("ledger.sqlite"))
    let current = Ledger()
    try database.save(current)
    var damaged = fixture()
    damaged.images[damaged.ledger.sources[0].file] = Data("Changed bytes".utf8)
    XCTAssertThrowsError(try damaged.restore(to: database, current: current, folder: root))
    XCTAssertEqual(try database.load().people[0].id, current.people[0].id)
    XCTAssertTrue(try database.load().assets.isEmpty)
    XCTAssertFalse(
      FileManager.default.fileExists(atPath: root.appendingPathComponent("Originals").path))
  }
  func testMissingOriginalAndPathTraversalRejected() throws {
    var backup = fixture()
    backup.images = [:]
    XCTAssertThrowsError(try backup.validate())
    backup = fixture()
    let bytes = backup.images.values.first!
    backup.ledger.sources[0].file = "../ledger.sqlite"
    backup.images = ["../ledger.sqlite": bytes]
    XCTAssertThrowsError(try backup.validate())
  }
  func testInvalidAmountsAndIdentifiersRejected() throws {
    var ledger = fixture().ledger
    ledger.valuations[0].gain = Int64.min
    XCTAssertThrowsError(try ledger.validate())
    ledger = fixture().ledger
    ledger.valuations[0].cost = Int64.max
    XCTAssertThrowsError(try ledger.validate())
    ledger = fixture().ledger
    let loan = Loan(
      owner: ledger.people[0].id, person: "测试", direction: .lent, principal: 100,
      annualRate: 6, months: 1, method: .interestOnly, start: "2026-01-01", firstDue: "2026-02-01")
    ledger.loans = [loan, loan]
    XCTAssertThrowsError(try ledger.validate())
  }
}
