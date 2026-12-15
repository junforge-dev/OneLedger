import Foundation
import LedgerCore

enum CalendarDateInput {
  /// Accept familiar numeric and Chinese dates without locale-dependent parsing.
  static func parse(_ input: String, upperBound: Date? = nil) -> Date? {
    let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: "年", with: "-").replacingOccurrences(of: "月", with: "-")
      .replacingOccurrences(of: "日", with: "").replacingOccurrences(of: "/", with: "-")
      .replacingOccurrences(of: ".", with: "-")
    var parts = text.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
    if text.count == 8 && text.allSatisfy({ $0 >= "0" && $0 <= "9" }) {
      parts = [String(text.prefix(4)), String(text.dropFirst(4).prefix(2)), String(text.suffix(2))]
    }
    guard parts.count == 3, parts[0].count == 4, (1...2).contains(parts[1].count),
      (1...2).contains(parts[2].count), parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0 >= "0" && $0 <= "9" } }),
      let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
      let date = Day.date(String(format: "%04d-%02d-%02d", year, month, day)),
      upperBound.map({ date.ledgerDay <= $0.ledgerDay }) ?? true else { return nil }
    return date
  }
}
