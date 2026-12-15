import Foundation

public struct FundDescriptor: Codable, Equatable {
  public let code: String
  public let name: String
  public let type: String
  public init(code: String, name: String, type: String) { self.code = code; self.name = name; self.type = type }
}
public enum FundCatalog {
  public static func decode(_ data: Data) throws -> [FundDescriptor] {
    guard data.count < 15_000_000, let text = String(data: data, encoding: .utf8),
      let start = text.firstIndex(of: "["), let end = text.lastIndex(of: "]") else {
      throw LedgerError.invalid("基金目录格式不正确")
    }
    // Parse the public JSON array only; downloaded JavaScript is never executed.
    let rows = try JSONDecoder().decode([[String]].self, from: Data(text[start...end].utf8))
    let result = rows.compactMap { row -> FundDescriptor? in
      guard row.count >= 4, row[0].range(of: #"^\d{6}$"#, options: .regularExpression) != nil else { return nil }
      return FundDescriptor(code: row[0], name: row[2], type: row[3])
    }
    guard !result.isEmpty else { throw LedgerError.invalid("基金目录为空") }
    return result
  }
  public static func match(code: String, name: String, in entries: [FundDescriptor]) -> FundDescriptor? {
    let code = code.trimmingCharacters(in: .whitespacesAndNewlines)
    if !code.isEmpty { return entries.first { $0.code == code } }
    let matches = entries.filter { Asset.normalized($0.name) == Asset.normalized(name) }
    return matches.count == 1 ? matches[0] : nil
  }
}
