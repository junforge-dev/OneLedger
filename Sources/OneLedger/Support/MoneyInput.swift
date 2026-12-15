import Foundation
import LedgerCore

/// Presentation only: keep the user's fractional digits and never round invalid input.
enum MoneyInput {
  /// Round only the secondary label. The editable amount remains exact in yuan.
  static func wanLabel(_ input: String) -> String? {
    guard let cents = Money.parse(input), cents.magnitude >= 1_000_000 else { return nil }
    let hundredths = Money.round(Decimal(cents) / 10_000)
    let prefix = cents.isMultiple(of: 10_000) ? "" : "≈"
    return prefix + Money.input(hundredths) + " 万元"
  }

  static func editable(_ input: String) -> String {
    input.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "，", with: "")
      .replacingOccurrences(of: "¥", with: "").replacingOccurrences(of: "￥", with: "")
      .replacingOccurrences(of: "−", with: "-").trimmingCharacters(in: .whitespacesAndNewlines)
  }
  static func grouped(_ input: String) -> String {
    let raw = editable(input)
    guard raw.range(of: #"^[+-]?[0-9]+(?:\.[0-9]{0,2})?$"#, options: .regularExpression) != nil else { return input }
    let sign = raw.first == "-" || raw.first == "+" ? String(raw.prefix(1)) : ""
    let digits = sign.isEmpty ? raw : String(raw.dropFirst())
    let parts = digits.split(separator: ".", omittingEmptySubsequences: false)
    let integer = Array(parts[0])
    let formatted = integer.enumerated().map { index, digit in
      (index > 0 && (integer.count - index) % 3 == 0 ? "," : "") + String(digit)
    }.joined()
    return sign + formatted + (parts.count == 2 ? "." + parts[1] : "")
  }
}
