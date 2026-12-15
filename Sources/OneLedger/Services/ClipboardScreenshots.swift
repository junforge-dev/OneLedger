import AppKit
import LedgerCore

enum ClipboardScreenshots {
  static func prepare(_ images: [NSImage], in folder: URL) throws -> [URL] {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return try images.map { image in
      guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
        let png = bitmap.representation(using: .png, properties: [:]) else {
        throw LedgerError.invalid("剪贴板图片无法读取，请保存为 PNG 后选择截图。")
      }
      let url = folder.appendingPathComponent(UUID().uuidString + ".png")
      try png.write(to: url, options: .atomic)
      return url
    }
  }
}
