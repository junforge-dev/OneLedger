import XCTest
@testable import LedgerCore

final class ScreenshotAmountTests: XCTestCase {
  func testFundPendingAmountDoesNotChangeScreenshotTotalOrPrincipal() throws {
    func box(_ text: String, _ x: Double, _ y: Double) -> TextBox {
      TextBox(text: text, x: x, y: y, width: 0.15, height: 0.02, confidence: 1)
    }
    let source = String(repeating: "a", count: 64)
    var document = OCRDocument(hash: source, boxes: [
      box("测试基金A", 0.1, 0.3), box("12,000.00", 0.55, 0.3), box("2,000.00", 0.8, 0.3),
    ])
    let confirmed = try XCTUnwrap(ScreenshotParser.parse(document).rows.first)
    document.boxes.append(box("买入中 合计 500.00", 0.1, 0.36))
    let pending = try XCTUnwrap(ScreenshotParser.parse(document).rows.first)
    XCTAssertEqual(pending.value, confirmed.value)
    XCTAssertEqual(pending.costCandidate, confirmed.costCandidate)
    XCTAssertEqual(pending.costCandidate, 1_000_000)
    XCTAssertEqual(pending.pending, 50_000)
    XCTAssertFalse(pending.warnings.contains { $0.contains("买入中") })

    var ledger = Ledger()
    ledger.sources = [ImportSource(id: source, file: source + ".png", rawText: document.text)]
    let asset = Asset(owner: ledger.people[0].id, account: "平台", name: pending.name, kind: .fund)
    _ = try ledger.applyFundScreenshots([ImportRecord(asset: asset,
      valuation: Valuation(asset: asset.id, date: "2026-09-30", value: pending.value,
        gain: pending.gain, pending: pending.pending, source: source))])
    XCTAssertEqual(ledger.totals(on: "2026-09-30").assets, 1_200_000)
    XCTAssertEqual(ledger.month("2026-09").cost, 1_000_000)
    XCTAssertEqual(ledger.month("2026-09").holdingGain, 200_000)
  }
}
