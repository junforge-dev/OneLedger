import AppKit
import XCTest
@testable import OneLedger

final class ClipboardScreenshotTests: XCTestCase {
  @MainActor func testPreparedClipboardImagesRemainReadableAndKeepPixelData() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 100,
      pixelsHigh: 100, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    let white = NSColor(deviceRed: 1, green: 1, blue: 1, alpha: 1)
    for x in 0..<100 { for y in 0..<100 { bitmap.setColor(white, atX: x, y: y) } }
    let image = NSImage(size: NSSize(width: 100, height: 100))
    image.addRepresentation(bitmap)
    let urls = try ClipboardScreenshots.prepare([image, image], in: folder)
    XCTAssertEqual(urls.count, 2)
    XCTAssertNotEqual(urls[0], urls[1])
    for url in urls {
      XCTAssertEqual(url.pathExtension, "png")
      let decoded = try XCTUnwrap(NSBitmapImageRep(data: try Data(contentsOf: url)))
      XCTAssertEqual(decoded.pixelsWide, 100)
      XCTAssertEqual(decoded.pixelsHigh, 100)
      let color = try XCTUnwrap(decoded.colorAt(x: 50, y: 50)?.usingColorSpace(.deviceRGB))
      XCTAssertEqual(color.redComponent, 1, accuracy: 0.01)
      XCTAssertEqual(color.greenComponent, 1, accuracy: 0.01)
      XCTAssertEqual(color.blueComponent, 1, accuracy: 0.01)
      XCTAssertEqual(color.alphaComponent, 1, accuracy: 0.01)
    }
    XCTAssertEqual(try Data(contentsOf: urls[0]), try Data(contentsOf: urls[1]),
      "Identical clipboard images must keep the same content for downstream hash deduplication")
  }

  @MainActor func testUnwritableClipboardDestinationReportsAnError() async throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    try Data("not a directory".utf8).write(to: file)
    XCTAssertThrowsError(try ClipboardScreenshots.prepare([], in: file))
  }
}
