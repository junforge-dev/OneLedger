import Foundation

public struct Person: Codable, Identifiable, Hashable {
  public var id: UUID
  public var name: String
  public init(id: UUID = UUID(), name: String) {
    self.id = id
    self.name = name
  }
}
public enum AssetKind: String, Codable, CaseIterable, Identifiable {
  case fund = "基金"
  case cash = "现金与存款"
  case pension = "个人养老金"
  case gold = "黄金"
  case other = "其他资产"
  case debt = "其他负债"
  public var id: String { rawValue }
}
public struct Asset: Codable, Identifiable, Hashable {
  public var id: UUID
  public var owner: UUID
  public var account: String
  public var name: String
  public var code: String
  public var kind: AssetKind
  public var category: String
  public var creditCardAccount: CreditCardAccount? = nil
  public init(
    id: UUID = UUID(), owner: UUID, account: String, name: String, code: String = "",
    kind: AssetKind, category: String = "待分类"
  ) {
    self.id = id
    self.owner = owner
    self.account = account
    self.name = name
    self.code = code
    self.kind = kind
    self.category = category
  }
  public var identity: String {
    "\(owner)|\(account)|\(kind.rawValue)|\(code.isEmpty ? Self.normalized(name) : code)"
  }
  public static func normalized(_ s: String) -> String {
    s.lowercased().replacingOccurrences(of: "（", with: "(").replacingOccurrences(of: "）", with: ")")
      .filter { !$0.isWhitespace }
  }
}
public struct Valuation: Codable, Identifiable, Hashable {
  public var id: UUID
  public var asset: UUID
  public var date: String
  public var value: Int64
  public var cost: Int64?
  public var gain: Int64?
  public var pending: Int64?
  public var source: String?
  public var screenshotHoldings: [ScreenshotHolding]? = nil
  public var note: String
  /// Older imports wrote process messages into the user-owned note field.
  /// Keep the stored value for compatibility, but do not prefill those messages in editors.
  public var userNote: String {
    switch note {
    case "截图核对入账", "存在买入中交易，金额口径需核对", "养老金账户总额（含产品明细）": return ""
    default: return note
    }
  }
  /// An explicit correction wins; otherwise derive from the screenshot's amount and gain.
  public var holdingCost: Int64? { cost ?? Money.holdingPrincipal(value: value, gain: gain) }
  public init(
    id: UUID = UUID(), asset: UUID, date: String, value: Int64, cost: Int64? = nil,
    gain: Int64? = nil, pending: Int64? = nil, source: String? = nil, note: String = ""
  ) {
    self.id = id
    self.asset = asset
    self.date = date
    self.value = value
    self.cost = cost
    self.gain = gain
    self.pending = pending
    self.source = source
    self.note = note
  }
}
public enum FlowKind: String, Codable, CaseIterable, Identifiable {
  case buy = "申购"
  case sell = "赎回"
  case dividend = "现金分红"
  case fee = "另付费用"
  public var id: String { rawValue }
}
public struct InvestmentFlow: Codable, Identifiable, Hashable {
  public var id = UUID()
  public var asset: UUID
  public var date: String
  public var kind: FlowKind
  public var amount: Int64
  public init(asset: UUID, date: String, kind: FlowKind, amount: Int64) {
    self.asset = asset
    self.date = date
    self.kind = kind
    self.amount = amount
  }
}
public struct MonthConfirmation: Codable, Hashable {
  public var asset: UUID
  public var month: String
  public init(asset: UUID, month: String) {
    self.asset = asset
    self.month = month
  }
}
public struct ImportSource: Codable, Identifiable, Hashable {
  public var id: String
  public var file: String
  public var importedAt: String
  public var rawText: String
  public init(id: String, file: String, rawText: String) {
    self.id = id
    self.file = file
    self.importedAt = Day.today
    self.rawText = rawText
  }
}
public struct Ledger: Codable {
  public var version = 1
  public var people: [Person] = [Person(name: "我")]
  public var categories = ["纳斯达克", "海外", "消费", "科技", "债券", "医疗", "新能源", "综合", "待分类"]
  public var assets: [Asset] = []
  public var valuations: [Valuation] = []
  public var flows: [InvestmentFlow] = []
  public var confirmations: [MonthConfirmation] = []
  public var loans: [Loan] = []
  public var sources: [ImportSource] = []
  public var assetScreenshots: [AssetScreenshot]? = nil
  public var pensionSnapshots: [PensionSnapshot]? = nil
  public var pensionMovements: [PensionMovement]? = nil
  public init() {}
  public func latest(_ asset: UUID, on date: String = Day.today) -> Valuation? {
    valuations.filter { $0.asset == asset && $0.date <= date }.max { $0.date < $1.date }
  }
  /// A month's balance must be recorded in that month; never inherit an older balance.
  public func valuation(_ asset: UUID, in month: String, on date: String? = nil) -> Valuation? {
    let end = date ?? min(Day.monthEnd(month), Day.today)
    guard let value = latest(asset, on: end), value.date.hasPrefix(month + "-") else { return nil }
    return value
  }
  public mutating func put(_ v: Valuation) {
    valuations.removeAll { $0.asset == v.asset && $0.date == v.date }
    valuations.append(v)
  }
  public func validate() throws {
    guard version == 1 else { throw LedgerError.invalid("不支持的备份版本") }
    guard Set(people.map(\.id)).count == people.count, !people.isEmpty,
      people.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespaces).isEmpty })
    else { throw LedgerError.invalid("成员数据无效") }
    guard Set(assets.map(\.id)).count == assets.count,
      Set(assets.map(\.identity)).count == assets.count
    else { throw LedgerError.invalid("存在重复账户持仓") }
    for asset in assets {
      if let card = asset.creditCardAccount {
        guard asset.kind == .debt else { throw LedgerError.invalid("信用卡账户必须属于负债") }
        try card.validate()
      }
    }
    let ps = Set(people.map(\.id))
    let ids = Set(assets.map(\.id))
    guard assets.allSatisfy({ ps.contains($0.owner) && !$0.name.isEmpty && !$0.account.isEmpty })
    else { throw LedgerError.invalid("账户归属或名称无效") }
    guard
      valuations.allSatisfy({
        ids.contains($0.asset) && Day.date($0.date) != nil && $0.value >= 0
          && $0.value <= 100_000_000_000_000 && ($0.cost ?? 0) >= 0 && ($0.pending ?? 0) >= 0
      })
    else { throw LedgerError.invalid("估值记录无效") }
    guard Set(valuations.map { "\($0.asset)|\($0.date)" }).count == valuations.count else {
      throw LedgerError.invalid("存在重复估值日期")
    }
    guard Set(valuations.map(\.id)).count == valuations.count,
      Set(flows.map(\.id)).count == flows.count, Set(loans.map(\.id)).count == loans.count,
      Set(categories).count == categories.count,
      categories.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
    else { throw LedgerError.invalid("存在重复记录标识或无效分类") }
    guard flows.allSatisfy({ ids.contains($0.asset) && Day.date($0.date) != nil && $0.amount > 0 }),
      confirmations.allSatisfy({ ids.contains($0.asset) && Day.date($0.month + "-01") != nil })
    else { throw LedgerError.invalid("资金流水无效") }
    guard Set(sources.map(\.id)).count == sources.count,
      Set(sources.map(\.file)).count == sources.count,
      sources.allSatisfy({
        $0.id.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil
          && $0.file.hasPrefix($0.id + ".") && !$0.file.contains("/")
          && !$0.file.contains("\\") && !$0.file.contains("..")
      }),
      valuations.allSatisfy({ v in v.source == nil || sources.contains { $0.id == v.source } })
    else { throw LedgerError.invalid("原图来源或文件名无效") }
    let screenshots = assetScreenshots ?? []
    guard Set(screenshots.map(\.id)).count == screenshots.count,
      screenshots.allSatisfy({ image in ps.contains(image.owner) && Day.date(image.month + "-01") != nil
        && Day.date(image.date) != nil && image.date.hasPrefix(image.month + "-")
        && sources.contains(where: { $0.id == image.source }) })
    else { throw LedgerError.invalid("月度截图记录无效") }
    // Validate before any analytics sums. Invalid backup amounts should produce
    // an error, never trap the process or overflow the displayed balance.
    var magnitude: Int64 = 0
    func include(_ amount: Int64) throws {
      guard (-100_000_000_000_000...100_000_000_000_000).contains(amount) else {
        throw LedgerError.invalid("记录中的金额超出支持范围")
      }
      let (sum, overflow) = magnitude.addingReportingOverflow(abs(amount))
      guard !overflow, sum <= Int64.max / 4 else { throw LedgerError.invalid("账本金额合计超出支持范围") }
      magnitude = sum
    }
    for v in valuations {
      try include(v.value)
      try include(v.cost ?? 0)
      try include(v.gain ?? 0)
      try include(v.pending ?? 0)
      if let holdings = v.screenshotHoldings {
        guard !holdings.isEmpty, Set(holdings.map(\.source)).count == holdings.count,
          assets.contains(where: { $0.id == v.asset && $0.kind == .fund }),
          holdings.allSatisfy({ holding in sources.contains(where: { $0.id == holding.source })
            && Day.date(holding.date) != nil && holding.date.prefix(7) == v.date.prefix(7)
            && holding.date <= v.date && holding.value >= 0 && (holding.cost ?? 0) >= 0 && (holding.pending ?? 0) >= 0 }) else {
          throw LedgerError.invalid("截图持仓来源无效")
        }
        for holding in holdings {
          try include(holding.value); try include(holding.cost ?? 0)
          try include(holding.gain ?? 0); try include(holding.pending ?? 0)
        }
        let combined = try Valuation.combining(holdings, asset: v.asset, id: v.id)
        guard combined.date == v.date, combined.value == v.value, combined.cost == v.cost, combined.gain == v.gain,
          combined.pending == v.pending, combined.source == v.source else {
          throw LedgerError.invalid("截图持仓合计与估值不一致")
        }
      }
    }
    for flow in flows { try include(flow.amount) }
    for snapshot in pensionSnapshots ?? [] {
      try include(snapshot.total); try include(snapshot.cash); try include(snapshot.gain ?? 0)
      for holding in snapshot.holdings { try include(holding.value); try include(holding.gain ?? 0) }
    }
    for movement in pensionMovements ?? [] { try include(movement.amount) }
    try validatePension()
    for loan in loans {
      guard ps.contains(loan.owner) else { throw LedgerError.invalid("借贷归属无效") }
      try include(loan.principal)
      for payment in loan.payments {
        try include(payment.principal)
        try include(payment.interest)
      }
      guard ((loan.attachmentSources ?? []) + (loan.receipts ?? []).flatMap(\.attachmentSources)).allSatisfy({ hash in sources.contains { $0.id == hash } }) else {
        throw LedgerError.invalid("借贷附件来源缺失")
      }
      try loan.validate()
    }
  }
}
