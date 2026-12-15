import SwiftUI
import XCTest
@testable import OneLedger

final class LedgerPaletteTests: XCTestCase {
  private func luminance(_ value: Color) throws -> CGFloat {
    let color = try XCTUnwrap(NSColor(value).usingColorSpace(.sRGB))
    func linear(_ x: CGFloat) -> CGFloat {
      x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(color.redComponent) + 0.7152 * linear(color.greenComponent)
      + 0.0722 * linear(color.blueComponent)
  }

  private func check(_ text: Color, on surface: Color, file: StaticString = #filePath, line: UInt = #line) throws {
    let a = try luminance(text), b = try luminance(surface)
    XCTAssertGreaterThanOrEqual((max(a, b) + 0.05) / (min(a, b) + 0.05), 4.5, file: file, line: line)
  }

  @MainActor func testLightAndDarkTextContrast() async throws {
    for mode in [NSAppearance.Name.aqua, .darkAqua] {
      let appearance = try XCTUnwrap(NSAppearance(named: mode))
      appearance.performAsCurrentDrawingAppearance {
        do {
          for background in [Palette.canvas, Palette.surface, Palette.control] {
            for color in [Palette.ink, Palette.muted] + LedgerTheme.allCases.map(\.color) {
              try check(color, on: background)
            }
          }
          for theme in LedgerTheme.allCases {
            try check(.white, on: theme.solidColor)
            for stop in theme.banner { try check(.white, on: stop) }
          }
        } catch { XCTFail(String(describing: error)) }
      }
    }
  }
}
