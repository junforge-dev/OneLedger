import Foundation

public struct ParsedPension: Codable {
  public var total: Int64?
  public var gain: Int64?
  public var cash: Int64?
}
extension ScreenshotParser {
  public static func isPensionName(_ name: String) -> Bool {
    let value = Asset.normalized(name).trimmingCharacters(in: CharacterSet(charactersIn: ">〉"))
    return value.hasSuffix("y") && ["基金", "混合", "ETF", "FOF", "养老", "指数"].contains { name.localizedCaseInsensitiveContains($0) }
  }
  static func pensionRows(_ doc: OCRDocument) -> [ImportRow] {
    let names = doc.boxes.filter { $0.x < 0.3 && isPensionName($0.text) }
    return names.enumerated().compactMap { i, name in
      let end = i + 1 < names.count ? names[i + 1].y : 1
      let region = doc.boxes.filter { $0.y > name.y && $0.y < end }
      guard let amount = region.first(where: { $0.x > 0.65 && number($0.text) != nil }), let value = number(amount.text) else { return nil }
      var gain: Int64?
      if let label = region.first(where: { $0.text.contains("持仓收益") }) {
        gain = number(label.text.replacingOccurrences(of: "持仓收益", with: ""))
        if gain == nil {
          gain = region.first(where: { $0.x > 0.17 && $0.x < 0.6 && abs($0.midY - label.midY) < 0.015 && number($0.text) != nil }).flatMap { number($0.text) }
        }
      }
      return ImportRow(name: name.text.trimmingCharacters(in: .whitespacesAndNewlines), kind: .pension, category: category(name.text), value: value, gain: gain, costCandidate: nil, pending: nil, source: doc.hash, warnings: ["Y 份额：按养老金账户内持仓识别，买入金额不等于年度缴存"])
    }
  }
  static func pensionHeader(_ doc: OCRDocument) -> ParsedPension {
    let total = doc.boxes.first { $0.y > 0.13 && $0.y < 0.23 && $0.x < 0.4 && number($0.text) != nil }.flatMap { number($0.text) }
    let gain = doc.boxes.first { $0.y > 0.13 && $0.y < 0.23 && $0.x > 0.6 && number($0.text) != nil }.flatMap { number($0.text) }
    let cash = doc.boxes.first { $0.x > 0.6 && $0.y > 0.22 && $0.y < 0.3 && number($0.text) != nil }.flatMap { number($0.text) }
    return ParsedPension(total: total, gain: gain, cash: cash)
  }
}
