import Foundation

public struct ImportRow: Codable, Identifiable, Hashable {
  public var id = UUID()
  public var name: String
  public var kind: AssetKind
  public var category: String
  public var value: Int64
  public var gain: Int64?
  public var costCandidate: Int64?
  public var pending: Int64?
  public var source: String
  public var warnings: [String]
}
public struct ParsedScreenshot: Codable {
  public var document: OCRDocument
  public var rows: [ImportRow]
  public var platform: String
  public var warnings: [String]
  public var pensionDetails: ParsedPension? = nil
}
public enum ScreenshotParser {
  public static func platform(_ document: OCRDocument) -> String {
    let header = document.boxes.filter { $0.y < 0.28 }.map(\.text).joined(separator: " ")
    if header.contains("京东") { return "京东金融" }
    if header.contains("支付宝") || header.contains("蚂蚁财富") { return "支付宝" }
    if header.contains("微信") || header.contains("理财通") { return "微信" }
    if header.contains("招商银行") || header.contains("招行") { return "招行" }
    let text = document.text
    // A combination of account-overview labels is a layout signature, not a fund issuer name.
    if text.contains("账户总览") && text.contains("专项账户") && text.contains("直接可用") { return "招行" }
    return "待填写平台"
  }
  public static func number(_ text: String) -> Int64? {
    var s = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(
      of: " ", with: ""
    ).replacingOccurrences(of: "，", with: ",").replacingOccurrences(of: "−", with: "-")
    while let last = s.last, [">", "〉", "元", "¥", "￥"].contains(String(last)) { s.removeLast() }
    // Vision sometimes interprets thousands separators as decimal points.
    let parts = s.split(separator: ".", omittingEmptySubsequences: false)
    if parts.count > 2, parts.last?.count == 2,
      parts.dropFirst().dropLast().allSatisfy({ $0.count == 3 })
    {
      s = parts.dropLast().joined() + "." + parts.last!
    }
    return Money.parse(s)
  }
  public static func category(_ name: String) -> String {
    if name.contains("生物科技") { return "医疗" }
    if name.contains("纳斯达克") || name.contains("纳指") { return "纳斯达克" }
    if name.contains("白酒") || name.contains("消费") { return "消费" }
    if name.contains("新能源") { return "新能源" }
    if name.contains("科技") || name.contains("互联网") || name.contains("数字经济") || name.contains("专精特新")
    {
      return "科技"
    }
    if name.contains("债") || name.contains("同业存单") { return "债券" }
    if name.contains("QDII") || name.contains("全球") || name.contains("海外") || name.contains("日经")
      || name.contains("美国")
    {
      return "海外"
    }
    return "综合"
  }
  public static func parse(_ document: OCRDocument) -> ParsedScreenshot {
    let bank = document.text.contains("账户总览")
    let jd = document.text.contains("京东")
    let pensionLayout = document.text.contains("个人中心") && document.boxes.contains { isPensionName($0.text) }
    let rows = pensionLayout ? pensionRows(document) : bank ? bankRows(document) : fundRows(document)
    let pension = pensionLayout ? pensionHeader(document) : rows.contains { $0.kind == .pension && isPensionName($0.name) } ? ParsedPension(total: nil, gain: nil, cash: nil) : nil
    var warnings = ["核对图片中的账户、估值日期和基金完整名称；缺失条目不会视为清仓。"]
    if jd { warnings.append("京东页面只展示部分持仓，请核对是否完整。") }
    if rows.isEmpty { warnings.append("未识别到支持的持仓布局，可查看原文并手动录入。") }
    return ParsedScreenshot(
      document: document, rows: rows, platform: platform(document), warnings: warnings, pensionDetails: pension)
  }
  private static func fundRows(_ doc: OCRDocument) -> [ImportRow] {
    let boxes = doc.boxes
    let anchors = boxes.filter { b in
      b.y > 0.24 && b.y < 0.92 && b.x > 0.44 && b.x < 0.7 && !b.text.hasPrefix("+")
        && !b.text.hasPrefix("-") && !b.text.contains("%") && number(b.text) != nil
        && boxes.contains(where: {
          $0.x > 0.7 && abs($0.midY - b.midY) < 0.014 && number($0.text) != nil
        })
    }
    return anchors.enumerated().compactMap { index, b in
      let end = index + 1 < anchors.count ? anchors[index + 1].y : 0.92
      let nameBoxes = boxes.filter {
        $0.x < 0.45 && $0.y >= b.y - 0.009 && $0.y < b.y + 0.05 && $0.y < end - 0.008
          && !["交易", "金选", "持仓盈利", "市场解读", "产品提醒", "大家", "今日", "近1", "近 1"].contains(
            where: $0.text.contains)
      }
      let name = nameBoxes.map(\.text).joined().replacingOccurrences(of: "（", with: "(")
        .replacingOccurrences(of: "）", with: ")").replacingOccurrences(of: "QDIl", with: "QDII")
        .replacingOccurrences(of: "QDll", with: "QDII")
      guard !name.isEmpty, let value = number(b.text), value >= 0 else { return nil }
      let g = boxes.filter { $0.x > 0.7 && abs($0.midY - b.midY) < 0.014 && !$0.text.contains("%") }
        .min { abs($0.midY - b.midY) < abs($1.midY - b.midY) }.flatMap { number($0.text) }
      let pendingBox = boxes.first { $0.y > b.y && $0.y < end && $0.text.contains("买入中") }
      var pending: Int64?
      if let t = pendingBox?.text,
        let r = t.range(of: #"合计\s*([\d,.]+)"#, options: .regularExpression)
      {
        pending = number(String(t[r]).replacingOccurrences(of: "合计", with: ""))
      }
      var warnings = ["名称、份额及代码需要核对"]
      var candidate = g.map { value - $0 }
      let kind: AssetKind = isPensionName(name) ? .pension : .fund
      if kind != .fund && pending != nil {
        candidate = nil
        warnings.append("含买入中交易，本金待确认")
      }
      if let gain = g, let c = candidate, c > 0,
        let rateBox = boxes.first(where: {
          $0.x > 0.74 && $0.y > b.y && $0.y < b.y + 0.05 && $0.text.contains("%")
        })
      {
        let rate = Double(
          rateBox.text.replacingOccurrences(of: "%", with: "").replacingOccurrences(
            of: ",", with: "."))
        if let rate, abs(Double(gain) / Double(c) * 100 - rate) > 0.12 {
          candidate = nil
          warnings.append("金额与展示收益率口径不一致")
        }
      }
      if let c = candidate, c < 0 {
        candidate = nil
        warnings.append("无法推算持仓成本")
      }
      return ImportRow(
        name: name, kind: kind, category: category(name), value: value, gain: g,
        costCandidate: candidate, pending: pending, source: doc.hash, warnings: warnings)
    }
  }
  private static func bankRows(_ doc: OCRDocument) -> [ImportRow] {
    let boxes = doc.boxes
    let amounts = boxes.filter { $0.x > 0.6 && $0.y > 0.1 && number($0.text) != nil }
    return amounts.compactMap { b in
      guard let value = number(b.text), value >= 0 else { return nil }
      let labels = boxes.filter {
        $0.x < 0.6 && $0.y > b.y - 0.055 && $0.y < b.y + 0.012
          && !["昨日收益", "持仓收益", "持仓金额"].contains(where: $0.text.hasPrefix) && number($0.text) == nil
      }
      guard let label = labels.last else { return nil }
      var name = label.text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(
        of: "、", with: "")
      if name.hasPrefix("投资") || name.hasPrefix("专项账户") || name == "基金-" || name == "基金" {
        return nil
      }
      let kind: AssetKind
      if name.contains("直接可用") {
        kind = .cash
        name = "直接可用"
      } else if name == "个人养老金" {
        kind = .pension
      } else if name == "黄金" {
        kind = .gold
      } else if name == "理财" {
        kind = .other
      } else if name.contains("基金") || name.contains("混合") || name.contains("指数")
        || name.contains("股票")
      {
        kind = .fund
      } else {
        return nil
      }
      var gain: Int64?
      if kind == .fund,
        let label = boxes.first(where: { $0.text.hasPrefix("持仓收益") && $0.y > b.y && $0.y < b.y + 0.06 })
      {
        gain = number(label.text.replacingOccurrences(of: "持仓收益", with: "")) ?? boxes.first(where: {
          $0.x > 0.2 && $0.x < 0.6 && abs($0.midY - label.midY) < 0.014 && number($0.text) != nil
        }).flatMap { number($0.text) }
      }
      name = name.replacingOccurrences(of: "（", with: "(").replacingOccurrences(of: "）", with: ")")
      return ImportRow(
        name: name, kind: kind, category: kind == .fund ? category(name) : kind.rawValue,
        value: value, gain: gain, costCandidate: kind == .fund ? gain.map { value - $0 } : nil,
        pending: nil, source: doc.hash, warnings: [kind == .pension ? "仅有余额，本金及收益未知" : "请核对名称及金额"])
    }
  }
}
