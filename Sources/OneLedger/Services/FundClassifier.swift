import Foundation
import LedgerCore
import Observation

@MainActor @Observable final class FundClassifier {
  struct Preferences: Codable {
    var online = false
    var keywords: [String: String] = [
      "纳斯达克": "纳斯达克,纳指", "海外": "海外,全球,美国,日经,标普,QDII",
      "消费": "消费,白酒,食品", "科技": "科技,互联网,数字经济,半导体,芯片,人工智能,专精特新",
      "债券": "债券,债,同业存单", "医疗": "医疗,医药,生物科技", "新能源": "新能源,光伏,电池"
    ]
  }
  var preferences = Preferences() { didSet { save() } }
  var message = ""
  var updating = false
  private var entries: [FundDescriptor] = []
  private var loadedAt: Date?
  private let folder: URL
  init(folder: URL) {
    self.folder = folder
    if let data = try? Data(contentsOf: folder.appendingPathComponent("Classification.json")),
       let prefs = try? JSONDecoder().decode(Preferences.self, from: data) { preferences = prefs }
    let cache = folder.appendingPathComponent("FundCatalog.json")
    if let data = try? Data(contentsOf: cache), let values = try? JSONDecoder().decode([FundDescriptor].self, from: data) {
      entries = values
      loadedAt = (try? cache.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }
    message = entries.isEmpty ? "尚未下载基金目录" : "已缓存 \(entries.count) 只基金"
  }
  private func save() {
    guard let data = try? JSONEncoder().encode(preferences) else { return }
    try? data.write(to: folder.appendingPathComponent("Classification.json"), options: .atomic)
  }
  func refresh(force: Bool = false) async {
    guard !updating else { return }
    if !force, let loadedAt, Date().timeIntervalSince(loadedAt) < 7 * 86400 { return }
    updating = true
    defer { updating = false }
    do {
      var request = URLRequest(url: URL(string: "https://fund.eastmoney.com/js/fundcode_search.js")!)
      request.timeoutInterval = 15
      let (data, response) = try await URLSession.shared.data(for: request)
      guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw LedgerError.invalid("基金目录服务暂不可用") }
      let decoded = try await Task.detached { try FundCatalog.decode(data) }.value
      let encoded = try JSONEncoder().encode(decoded)
      try encoded.write(to: folder.appendingPathComponent("FundCatalog.json"), options: .atomic)
      entries = decoded
      loadedAt = Date()
      message = "已更新 \(decoded.count) 只基金 · " + Date().ledgerDay
    } catch { message = "目录更新失败，继续使用本地分类：" + error.localizedDescription }
  }
  func classify(_ row: inout ReviewRow, categories: [String]) {
    guard row.kind == .fund else { return }
    let descriptor = preferences.online ? FundCatalog.match(code: row.code, name: row.name, in: entries) : nil
    if let descriptor {
      row.code = descriptor.code
      row.warnings.append("目录核对：\(descriptor.name) · \(descriptor.code) · \(descriptor.type)")
    }
    let text = (descriptor?.name ?? row.name) + " " + (descriptor?.type ?? "")
    // Specific directions win over the broad overseas category.
    let specific = ["医疗", "新能源", "纳斯达克"]
    let ordered = specific.filter(categories.contains) + categories.filter { !specific.contains($0) && $0 != "海外" } + categories.filter { $0 == "海外" }
    for category in ordered {
      let words = (preferences.keywords[category] ?? category).components(separatedBy: CharacterSet(charactersIn: ",，、\n"))
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
      if words.contains(where: { text.localizedCaseInsensitiveContains($0) }) {
        row.category = category; return
      }
    }
    row.category = categories.contains("待分类") ? "待分类" : categories.first ?? "待分类"
  }
}
