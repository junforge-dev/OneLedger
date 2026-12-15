import XCTest
@testable import LedgerCore

final class UserNoteTests: XCTestCase {
  func testLegacyProcessMessagesDoNotPrefillNotesOrChangeStoredData() throws {
    for message in ["截图核对入账", "存在买入中交易，金额口径需核对", "养老金账户总额（含产品明细）"] {
      let value = Valuation(asset: UUID(), date: "2026-09-30", value: 10000, note: message)
      XCTAssertEqual(value.userNote, "")
      let decoded = try JSONDecoder().decode(Valuation.self, from: JSONEncoder().encode(value))
      XCTAssertEqual(decoded.note, message)
      XCTAssertEqual(decoded.userNote, "")
    }
    let value = Valuation(asset: UUID(), date: "2026-09-30", value: 10000, note: "支付宝156 · 备用金")
    XCTAssertEqual(value.userNote, value.note)
  }

  func testPensionSnapshotsLeaveNotesEmptyAndPreserveUserNotesOnUpdate() {
    var ledger = Ledger()
    let asset = Asset(owner: ledger.people[0].id, account: "银行", name: "养老金", kind: .pension)
    ledger.assets = [asset]
    var snapshot = PensionSnapshot(asset: asset.id, date: "2026-09-30", total: 10000, gain: nil, cash: 10000, holdings: [])
    ledger.putPension(snapshot)
    XCTAssertEqual(ledger.valuations.first?.note, "")
    ledger.valuations[0].note = "本人缴存"
    snapshot.total = 12000; snapshot.cash = 12000
    ledger.putPension(snapshot)
    XCTAssertEqual(ledger.valuations.first?.note, "本人缴存")
    snapshot.date = "2026-10-01"
    ledger.putPension(snapshot)
    XCTAssertEqual(ledger.valuation(asset.id, in: "2026-10")?.note, "")
  }

  func testFundAccumulationAndPartialScreenshotDeletionPreserveUserNotes() throws {
    var ledger = Ledger()
    let owner = ledger.people[0].id
    let asset = Asset(owner: owner, account: "平台", name: "基金A", kind: .fund)
    let first = String(repeating: "a", count: 64), second = String(repeating: "b", count: 64)
    ledger.sources = [first, second].map { ImportSource(id: $0, file: $0 + ".png", rawText: "") }
    func record(_ source: String, date: String = "2026-09-30", value: Int64 = 10000) -> ImportRecord {
      ImportRecord(asset: asset, valuation: Valuation(asset: asset.id, date: date, value: value, source: source))
    }
    _ = try ledger.applyFundScreenshots([record(first)])
    XCTAssertEqual(ledger.valuations.first?.note, "")
    ledger.valuations[0].note = "两个账号分别持有"
    _ = try ledger.applyFundScreenshots([record(second, value: 20000)])
    XCTAssertEqual(ledger.valuations.first?.note, "两个账号分别持有")
    try ledger.removeScreenshot(AssetScreenshot(owner: owner, date: "2026-09-30", source: first, account: "平台"))
    XCTAssertEqual(ledger.valuations.first?.value, 20000)
    XCTAssertEqual(ledger.valuations.first?.note, "两个账号分别持有")
    _ = try ledger.applyFundScreenshots([record(second, value: 21000)])
    XCTAssertEqual(ledger.valuations.first?.note, "两个账号分别持有")
    _ = try ledger.applyFundScreenshots([record(first, date: "2026-10-01")])
    XCTAssertEqual(ledger.valuation(asset.id, in: "2026-10")?.note, "")
  }

  func testMonthlyReplacementPreservesOnlyNotesFromThatMonth() throws {
    var ledger = Ledger()
    let asset = Asset(owner: ledger.people[0].id, account: "银行", name: "现金", kind: .cash)
    ledger.assets = [asset]
    ledger.put(Valuation(asset: asset.id, date: "2026-08-31", value: 10000, note: "上个月的备注"))
    func record(_ date: String, value: Int64) -> ImportRecord {
      ImportRecord(asset: asset, valuation: Valuation(asset: asset.id, date: date, value: value))
    }
    _ = try ledger.applyImport([record("2026-09-15", value: 20000)], replacingMonth: true)
    XCTAssertEqual(ledger.valuation(asset.id, in: "2026-09")?.note, "")
    ledger.valuations[ledger.valuations.firstIndex { $0.date == "2026-09-15" }!].note = "用于房租"
    _ = try ledger.applyImport([record("2026-09-30", value: 30000)], replacingMonth: true)
    XCTAssertEqual(ledger.valuation(asset.id, in: "2026-09")?.note, "用于房租")
  }
}
