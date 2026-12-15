import Foundation
import LedgerCore

struct CashBalanceEntry: Identifiable, Equatable {
  let id: UUID
  var assetID: UUID?
  var account: String
  var name: String
  var amount: String
  var note: String
  var lastDate: String?
  init(asset: Asset? = nil, valuation: Valuation? = nil) {
    id = asset?.id ?? UUID()
    assetID = asset?.id
    account = asset?.account ?? ""
    name = asset?.name ?? ""
    amount = valuation.map { Money.input($0.value) } ?? ""
    note = valuation?.userNote ?? ""
    lastDate = valuation?.date
  }
  var removable: Bool { lastDate == nil }

  static func suggestions(from lines: [BalanceReview.Line], excluding rows: [Self]) -> [Self] {
    let ids = Set(rows.compactMap(\.assetID))
    let names = Set(rows.map { row in
      let name = row.name.trimmingCharacters(in: .whitespacesAndNewlines)
      return row.account.trimmingCharacters(in: .whitespacesAndNewlines)
        + "|" + Asset.normalized(name.isEmpty ? "余额" : name)
    })
    return lines.compactMap { item in
      let asset = item.asset
      guard item.status.pending, asset.kind == .cash, (item.previous?.value ?? 0) > 0,
        !ids.contains(asset.id), !names.contains(asset.account + "|" + Asset.normalized(asset.name))
      else { return nil }
      return CashBalanceEntry(asset: asset)
    }
  }

  var isEmpty: Bool { [account, name, amount, note].allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
}

extension LedgerStore {
  /// Validate and persist the whole table together, so a bad row cannot save a partial batch.
  @discardableResult func saveCashBalances(_ entries: [CashBalanceEntry], date: String, owner: UUID) throws -> Int {
    guard people.contains(where: { $0.id == owner }), Day.date(date) != nil, date <= Day.today else {
      throw LedgerError.invalid("请选择有效的账本和余额日期，日期不能晚于今天")
    }
    var prepared: [(CashBalanceEntry, String, String, Int64)] = []
    for (index, entry) in entries.enumerated() where !entry.isEmpty {
      let account = entry.account.trimmingCharacters(in: .whitespacesAndNewlines)
      let name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !account.isEmpty, let value = Money.parse(entry.amount), value >= 0 else {
        throw LedgerError.invalid("第 \(index + 1) 行：请填写银行 / 账户与有效余额（最多两位小数）")
      }
      prepared.append((entry, account, name.isEmpty ? "余额" : name, value))
    }
    guard !prepared.isEmpty else { throw LedgerError.invalid("请至少填写一行银行 / 账户与余额") }
    guard Set(prepared.map { $0.0.id }).count == prepared.count,
      Set(prepared.map { Asset(owner: owner, account: $0.1, name: $0.2, kind: .cash).identity }).count == prepared.count
    else { throw LedgerError.invalid("存在重复的现金记录") }
    try performUpdate { ledger in
      for image in ledger.screenshots(owner: owner, month: String(date.prefix(7))) { ledger.registerScreenshot(image) }
      for (entry, account, name, value) in prepared {
        let asset: Asset
        if let id = entry.assetID {
          guard var existing = ledger.assets.first(where: { $0.id == id && $0.owner == owner && $0.kind == .cash }) else {
            throw LedgerError.invalid("现金账户已不存在，请重新打开现金与实物页")
          }
          existing.account = account; existing.name = name
          asset = existing
          ledger.assets.removeAll { $0.id == id }
        } else {
          let candidate = Asset(owner: owner, account: account, name: name, kind: .cash)
          asset = ledger.assets.first { $0.identity == candidate.identity } ?? candidate
          ledger.assets.removeAll { $0.id == asset.id }
        }
        ledger.assets.append(asset)
        var valuation = ledger.valuations.first { $0.asset == asset.id && $0.date == date }
          ?? Valuation(asset: asset.id, date: date, value: value)
        valuation.source = nil
        valuation.value = value
        valuation.note = entry.note.trimmingCharacters(in: .whitespacesAndNewlines)
        ledger.put(valuation)
      }
    }
    return prepared.count
  }
}
