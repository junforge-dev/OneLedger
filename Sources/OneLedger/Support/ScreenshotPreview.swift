import AppKit
import ImageIO
import SwiftUI

struct ScreenshotPreview: View {
  let url: URL
  var maxPixels = 1000
  @State private var image: NSImage?
  var body: some View {
    Group {
      if let image { Image(nsImage: image).resizable().scaledToFit() }
      else { Image(systemName: "photo").foregroundStyle(.secondary) }
    }.task(id: url) {
      let pixels = maxPixels
      let cg = await Task.detached(priority: .utility) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil as CGImage? }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: pixels
        ] as CFDictionary)
      }.value
      guard !Task.isCancelled else { return }
      image = cg.map { NSImage(cgImage: $0, size: .zero) }
    }
  }
}
