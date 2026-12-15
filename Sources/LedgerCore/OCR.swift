import CryptoKit
import Foundation
import ImageIO
import Vision

public struct TextBox: Codable, Hashable {
  public var text: String
  public var x: Double
  public var y: Double
  public var width: Double
  public var height: Double
  public var confidence: Float
  public var midY: Double { y + height / 2 }
}
public struct OCRDocument: Codable {
  public var hash: String
  public var boxes: [TextBox]
  public var text: String { boxes.map(\.text).joined(separator: "\n") }
}
public enum ScreenshotOCR {
  public static func recognize(_ url: URL) throws -> OCRDocument {
    let data = try Data(contentsOf: url)
    guard data.count <= 40_000_000 else { throw LedgerError.invalid("图片超过 40 MB，请缩小后重试") }
    guard let src = CGImageSourceCreateWithData(data as CFData, nil),
      let image = CGImageSourceCreateImageAtIndex(src, 0, nil)
    else { throw LedgerError.invalid("无法读取图片：\(url.lastPathComponent)") }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["zh-Hans", "en-US"]
    request.usesLanguageCorrection = false
    try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
    var boxes = (request.results ?? []).compactMap { o -> TextBox? in
      guard let t = o.topCandidates(1).first else { return nil }
      let b = o.boundingBox
      return TextBox(
        text: t.string, x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height,
        confidence: t.confidence)
    }.sorted { abs($0.midY - $1.midY) < 0.005 ? $0.x < $1.x : $0.midY < $1.midY }
    // Full-screen recognition can drop a character in dense bank fund names.
    // Re-read only those name regions at their original pixel resolution.
    if boxes.contains(where: { $0.text.contains("账户总览") }) {
      for i in boxes.indices
      where boxes[i].x < 0.2 && boxes[i].y > 0.2
        && ["混合", "指数", "股票"].contains(where: boxes[i].text.contains)
      {
        let b = boxes[i]
        let w = Double(image.width)
        let h = Double(image.height)
        let rect = CGRect(
          x: max(0, b.x - 0.01) * w, y: max(0, b.y - 0.004) * h,
          width: min(1 - b.x + 0.01, b.width + 0.025) * w, height: (b.height + 0.009) * h
        ).integral
        guard let crop = image.cropping(to: rect) else { continue }
        let second = VNRecognizeTextRequest()
        second.recognitionLevel = .accurate
        second.recognitionLanguages = ["zh-Hans", "en-US"]
        second.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: crop, options: [:]).perform([second])
        if let text = second.results?.first?.topCandidates(1).first?.string,
          text.count > boxes[i].text.count
        {
          boxes[i].text = text
        }
      }
    }
    return OCRDocument(
      hash: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(), boxes: boxes)
  }
}
