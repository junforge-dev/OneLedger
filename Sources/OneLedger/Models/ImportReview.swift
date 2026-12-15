import Foundation
import LedgerCore

struct ReviewRow: Codable, Identifiable, Equatable {
  var id = UUID()
  var enabled = true
  var name: String
  var code = ""
  var category: String
  var kind: AssetKind
  var amount: String
  var gain: String
  var cost: String
  var useCost = false
  var pending: Int64?
  var warnings: [String]
  var automaticCost: Int64? {
    guard let value = Money.parse(amount) else { return nil }
    return Money.holdingPrincipal(value: value, gain: Money.parse(gain))
  }
  init(_ row: ImportRow) {
    name = row.name
    category = row.category
    kind = row.kind
    amount = Money.input(row.value)
    gain = row.gain.map(Money.input) ?? ""
    cost = row.costCandidate.map(Money.input) ?? ""
    pending = row.pending
    warnings = row.warnings
  }
}
struct ReviewImage: Codable, Identifiable {
  var id = UUID()
  var url: URL
  var filename: String? = nil
  var displayName: String { filename ?? "截图" }
  var parsed: ParsedScreenshot
  var account: String
  var rows: [ReviewRow]
  var note = ""
  var isPensionDetails = false
  var pensionTotal = ""
  var pensionGain = ""
  var pensionCash = "0"
  var pensionAsset: UUID? = nil
  init(url: URL, parsed: ParsedScreenshot) {
    self.url = url
    filename = url.lastPathComponent
    self.parsed = parsed
    account = parsed.platform == "待填写平台" ? "" : parsed.platform
    rows = parsed.rows.map(ReviewRow.init)
    if let pension = parsed.pensionDetails {
      isPensionDetails = true
      pensionTotal = pension.total.map(Money.input) ?? ""
      pensionGain = pension.gain.map(Money.input) ?? ""
      pensionCash = pension.cash.map(Money.input) ?? "0"
    }
  }
}
