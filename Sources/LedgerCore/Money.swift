import Foundation

public enum Money {
  public static func holdingPrincipal(value: Int64, gain: Int64?) -> Int64? {
    guard let gain else { return nil }
    let (result, overflow) = value.subtractingReportingOverflow(gain)
    return !overflow && result >= 0 ? result : nil
  }
  public static func parse(_ input: String) -> Int64? {
    let s = input.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "，", with: "")
      .replacingOccurrences(of: "¥", with: "").replacingOccurrences(of: "￥", with: "")
      .replacingOccurrences(of: "−", with: "-").trimmingCharacters(in: .whitespacesAndNewlines)
    guard let d = Decimal(string: s, locale: Locale(identifier: "en_US_POSIX")), d.isFinite,
      abs(d) <= Decimal(1_000_000_000_000)
    else { return nil }
    // Reject partial numeric matches (Decimal accepts trailing nonnumeric characters).
    guard s.range(of: #"^[+-]?[0-9]+(?:\.[0-9]{1,2})?$"#, options: .regularExpression) != nil else {
      return nil
    }
    return NSDecimalNumber(decimal: d * 100).int64Value
  }
  private static let formatterLock = NSLock()
  private static let currencyFormatter: NumberFormatter = {
    let formatter = NumberFormatter()
    formatter.numberStyle = .currency
    formatter.currencyCode = "CNY"
    formatter.locale = Locale(identifier: "zh_CN")
    formatter.minimumFractionDigits = 2
    formatter.maximumFractionDigits = 2
    return formatter
  }()
  public static func format(_ cents: Int64) -> String {
    formatterLock.lock()
    defer { formatterLock.unlock() }
    return currencyFormatter.string(from: NSDecimalNumber(decimal: Decimal(cents) / 100)) ?? "—"
  }
  public static func input(_ cents: Int64) -> String {
    NSDecimalNumber(decimal: Decimal(cents) / 100).stringValue
  }
  public static func round(_ value: Decimal) -> Int64 {
    var a = value
    var b = Decimal()
    NSDecimalRound(&b, &a, 0, .plain)
    return NSDecimalNumber(decimal: b).int64Value
  }
}

public enum Day {
  public static let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(secondsFromGMT: 0)!
    return c
  }()
  public static func string(_ date: Date) -> String {
    string(date, calendar: calendar)
  }
  private static func string(_ date: Date, calendar: Calendar) -> String {
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
  }
  public static var today: String {
    var local = calendar
    local.timeZone = .current
    return string(Date(), calendar: local)
  }
  public static func date(_ s: String) -> Date? {
    // Ledger dates have one strict, locale-independent format. Avoid allocating
    // a formatter for every installment while preserving invalid-date rejection.
    let bytes = Array(s.utf8)
    guard bytes.count == 10, bytes[4] == 45, bytes[7] == 45,
      bytes.enumerated().allSatisfy({ $0.offset == 4 || $0.offset == 7 || (48...57).contains($0.element) })
    else { return nil }
    func number(_ range: Range<Int>) -> Int { range.reduce(0) { $0 * 10 + Int(bytes[$1] - 48) } }
    let year = number(0..<4), month = number(5..<7), day = number(8..<10)
    guard year > 0, (1...12).contains(month), (1...31).contains(day),
      let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    return parts.year == year && parts.month == month && parts.day == day ? date : nil
  }
  public static func addMonths(_ s: String, _ n: Int) -> String {
    guard let d = date(s), let next = calendar.date(byAdding: .month, value: n, to: d) else {
      return s
    }
    return string(next)
  }
  public static func monthEnd(_ month: String) -> String {
    guard let d = date(month + "-01"), let next = calendar.date(byAdding: .month, value: 1, to: d),
      let last = calendar.date(byAdding: .day, value: -1, to: next)
    else { return month }
    return string(last)
  }
  public static func previousMonth(_ month: String) -> String {
    String(addMonths(month + "-01", -1).prefix(7))
  }
}

public enum LedgerError: LocalizedError {
  case invalid(String)
  public var errorDescription: String? {
    switch self {
    case .invalid(let s): return s
    }
  }
}
