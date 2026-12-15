import AppKit
import XCTest
@testable import OneLedger

final class YearAndPreviewTests: XCTestCase {
  func testNearbyYearsIncludePastFutureAndHistoricalSelectionWithoutLongRange() {
    XCTAssertEqual(NearbyYears.options(current: 2026, selected: 2026), Array(2021...2031))
    let historical = NearbyYears.options(current: 2026, selected: 1998, earliest: 1980)
    XCTAssertEqual(historical.count, 13)
    XCTAssertTrue(historical.contains(1998)); XCTAssertTrue(historical.contains(1980))
    XCTAssertEqual(NearbyYears.parse(" 1998 "), 1998)
    XCTAssertNil(NearbyYears.parse("2026abc")); XCTAssertNil(NearbyYears.parse("0"))
    XCTAssertNil(NearbyYears.parse("10000"))
  }
  @MainActor func testMagnificationPreservesCenterAndFitResetsScrollPosition() {
    let view = ScreenshotScrollView()
    view.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
    view.layoutSubtreeIfNeeded()
    XCTAssertTrue(view.allowsMagnification)
    let original = view.documentVisibleRect
    view.zoomAroundCenter(to: 2)
    let zoomed = view.documentVisibleRect
    XCTAssertEqual(view.magnification, 2, accuracy: 0.001)
    XCTAssertEqual(zoomed.midX, original.midX, accuracy: 1)
    XCTAssertEqual(zoomed.midY, original.midY, accuracy: 1)
    XCTAssertEqual(zoomed.width, original.width / 2, accuracy: 1)
    view.contentView.scroll(to: NSPoint(x: 70, y: 40))
    let panned = view.documentVisibleRect
    view.zoomAroundCenter(to: 3)
    XCTAssertEqual(view.documentVisibleRect.midX, panned.midX, accuracy: 1)
    XCTAssertEqual(view.documentVisibleRect.midY, panned.midY, accuracy: 1)
    view.zoomAroundCenter(to: 1)
    XCTAssertEqual(view.documentVisibleRect.origin.x, 0, accuracy: 1)
    XCTAssertEqual(view.documentVisibleRect.origin.y, 0, accuracy: 1)
    XCTAssertEqual(view.documentVisibleRect.size.width, original.width, accuracy: 1)
    view.zoomAroundCenter(to: 20)
    XCTAssertEqual(view.magnification, 4, accuracy: 0.001)
  }
  @MainActor func testResizingPreviewPreservesMagnificationAndRelativeCenter() {
    let view = ScreenshotScrollView()
    view.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
    view.layoutSubtreeIfNeeded(); view.zoomAroundCenter(to: 2)
    let old = view.documentVisibleRect
    view.frame.size = NSSize(width: 1000, height: 700)
    view.layoutSubtreeIfNeeded()
    XCTAssertEqual(view.magnification, 2, accuracy: 0.001)
    XCTAssertEqual(view.documentVisibleRect.midX / view.imageView.bounds.width, old.midX / 800, accuracy: 0.01)
    XCTAssertEqual(view.documentVisibleRect.midY / view.imageView.bounds.height, old.midY / 600, accuracy: 0.01)
  }
}
