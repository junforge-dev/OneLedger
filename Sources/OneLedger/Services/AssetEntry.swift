import Foundation
import LedgerCore

extension LedgerStore {
  func saveAssetInput(_ input: AssetInput, month: String) throws {
    let isCreditCard = input.kind == .debt && (input.creditCardAccount != nil
      || ledger.assets.first { $0.id == input.existing }?.creditCardAccount != nil)
    let enteredName = input.name.trimmingCharacters(in: .whitespacesAndNewlines)
    let name = isCreditCard && enteredName.isEmpty ? "信用卡" : enteredName
    let account = input.account.trimmingCharacters(in: .whitespacesAndNewlines)
    guard input.owner == owner, people.contains(where: { $0.id == input.owner }) else {
      throw LedgerError.invalid("请选择当前账本")
    }
    guard let value = Money.parse(input.amount), value >= 0, !name.isEmpty, !account.isEmpty else {
      throw LedgerError.invalid(isCreditCard ? "请填写银行与有效未还金额（最多两位小数）" : "请填写名称、平台与有效金额（最多两位小数）")
    }
    let cost = input.cost.isEmpty ? nil : Money.parse(input.cost)
    let gain = input.gain.isEmpty ? nil : Money.parse(input.gain)
    let pending = input.pending.isEmpty ? nil : Money.parse(input.pending)
    guard input.cost.isEmpty || (cost != nil && cost! >= 0), input.gain.isEmpty || gain != nil,
      input.pending.isEmpty || (pending != nil && pending! >= 0) else {
      throw LedgerError.invalid("本金、收益或买入中金额格式不正确")
    }
    guard Day.date(input.date) != nil, input.date.hasPrefix(month + "-"), input.date <= Day.today else {
      throw LedgerError.invalid("请选择 " + month + " 内的有效估值日期")
    }
    if let id = input.existing {
      guard ledger.assets.contains(where: { $0.id == id && $0.owner == input.owner && $0.kind == input.kind }) else {
        throw LedgerError.invalid("此资产已不存在，请重新打开记录")
      }
    }
    var asset = Asset(id: input.existing ?? UUID(), owner: input.owner, account: account, name: name,
      code: input.code.trimmingCharacters(in: .whitespacesAndNewlines), kind: input.kind, category: input.category)
    if input.existing == nil, let existing = try ledger.matchingAsset(asset) {
      asset.id = existing.id
      if asset.code.isEmpty { asset.code = existing.code }
      if asset.category == "待分类" { asset.category = existing.category }
    }
    asset.creditCardAccount = input.creditCardAccount ?? ledger.assets.first { $0.id == asset.id }?.creditCardAccount
    try performUpdate { next in
      if let duplicate = next.assets.first(where: { $0.id != asset.id && $0.identity == asset.identity }) {
        let hasHistory = next.valuations.contains { $0.asset == duplicate.id }
          || next.flows.contains { $0.asset == duplicate.id }
          || next.confirmations.contains { $0.asset == duplicate.id }
          || (next.pensionSnapshots ?? []).contains { $0.asset == duplicate.id }
          || (next.pensionMovements ?? []).contains { $0.asset == duplicate.id }
        guard !hasHistory else {
          throw LedgerError.invalid("\(account)的“\(name)”已有记录，请编辑已有账户，或用不同名称区分账户")
        }
        // Monthly deletion keeps account metadata for later reuse. An empty
        // placeholder must not prevent renaming the active account to it.
        next.assets.removeAll { $0.id == duplicate.id }
      }
      for image in next.screenshots(owner: input.owner, month: month) { next.registerScreenshot(image) }
      next.assets.removeAll { $0.id == asset.id }; next.assets.append(asset)
      next.put(Valuation(asset: asset.id, date: input.date, value: value, cost: cost, gain: gain, pending: pending, note: input.note))
    }
  }
}
