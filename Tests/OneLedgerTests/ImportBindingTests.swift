import SwiftUI
import XCTest
@testable import LedgerCore
@testable import OneLedger

final class ImportBindingTests: XCTestCase {
  private func image(_ name: String) -> ReviewImage {
    let row = ImportRow(name: name, kind: .fund, category: "科技", value: 10000,
      gain: 1000, costCandidate: 9000, pending: nil, source: name, warnings: [])
    let parsed = ParsedScreenshot(document: OCRDocument(hash: name, boxes: []), rows: [row],
      platform: "支付宝", warnings: [])
    return ReviewImage(url: URL(fileURLWithPath: "/private/tmp/\(name).png"), parsed: parsed)
  }

  @MainActor func testRetainedEditorStaysWithItsImageAfterEarlierImagesAreRemoved() async {
    let session = ImportSession(owner: UUID())
    let first = image("第一张"), second = image("第二张"), third = image("第三张")
    session.images = [first, second, third]
    let collection = Binding(get: { session.images }, set: { session.images = $0 })
    let editor = collection.identifiedElement(second)
    let amount = editor.rows.identifiedElement(second.rows[0]).amount
    session.images.removeFirst()
    amount.wrappedValue = "250.50"
    XCTAssertEqual(session.images[0].id, second.id)
    XCTAssertEqual(session.images[0].rows[0].amount, "250.50")
    XCTAssertEqual(session.images[1].rows[0].amount, "100")
    session.images.reverse()
    editor.account.wrappedValue = "招商银行"
    XCTAssertEqual(session.images.first { $0.id == second.id }?.account, "招商银行")
    XCTAssertEqual(session.images.first { $0.id == third.id }?.account, "支付宝")
  }

  @MainActor func testRetiringEditorCanReadAfterRemovalAndCannotOverwriteNextImage() async {
    let session = ImportSession(owner: UUID())
    let removed = image("移除"), remaining = image("保留")
    session.images = [removed, remaining]
    let editor = Binding(get: { session.images }, set: { session.images = $0 }).identifiedElement(removed)
    let row = editor.rows.identifiedElement(removed.rows[0])
    session.images.removeAll { $0.id == removed.id }
    // The retiring ForEach child still reads these during SwiftUI's final layout pass.
    XCTAssertEqual(row.amount.wrappedValue, "100")
    XCTAssertEqual(editor.isPensionDetails.wrappedValue, false)
    row.amount.wrappedValue = "999"
    editor.account.wrappedValue = "不应保存"
    XCTAssertEqual(session.images.count, 1)
    XCTAssertEqual(session.images[0].rows[0].amount, "100")
    XCTAssertEqual(session.images[0].account, "支付宝")
  }

  @MainActor func testRetainedRowsSurviveReorderAndFullClearAfterCommitOrReset() async {
    let session = ImportSession(owner: UUID())
    var selected = image("第一行")
    selected.rows.append(image("第二行").rows[0])
    session.images = [selected]
    let editor = Binding(get: { session.images }, set: { session.images = $0 }).identifiedElement(selected)
    let first = editor.rows.identifiedElement(selected.rows[0])
    let second = editor.rows.identifiedElement(selected.rows[1])
    session.images[0].rows.reverse()
    first.gain.wrappedValue = "-20"
    XCTAssertEqual(session.images[0].rows.first { $0.id == selected.rows[0].id }?.gain, "-20")
    session.images[0].rows.removeAll { $0.id == selected.rows[1].id }
    second.name.wrappedValue = "不应重新创建"
    XCTAssertEqual(session.images[0].rows.count, 1)
    XCTAssertEqual(second.name.wrappedValue, "第二行")
    session.images = [] // successful commit clears the review before its final layout pass
    XCTAssertEqual(first.amount.wrappedValue, "100")
    first.amount.wrappedValue = "999"
    XCTAssertTrue(session.images.isEmpty)
    session.reset(owner: UUID())
    XCTAssertEqual(editor.wrappedValue.id, selected.id)
    second.enabled.wrappedValue = false
    XCTAssertTrue(session.images.isEmpty)
  }
}
