import Foundation

struct NearbyYears {
  static func options(current: Int, selected: Int, earliest: Int? = nil) -> [Int] {
    let first = max(1, current - 5)
    let last = min(9999, current + 5)
    var years = Set(first...last)
    if (1...9999).contains(selected) { years.insert(selected) }
    if let earliest, (1...9999).contains(earliest) { years.insert(earliest) }
    return years.sorted()
  }
  static func parse(_ input: String) -> Int? {
    let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, text.count <= 4, text.allSatisfy({ $0 >= "0" && $0 <= "9" }),
      let year = Int(text), (1...9999).contains(year) else { return nil }
    return year
  }
}
