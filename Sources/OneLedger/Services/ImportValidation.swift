import Foundation
import LedgerCore

struct ImportProblem: Identifiable {
  let image: UUID
  let row: UUID?
  let message: String
  var id: String { "\(image)-\(row?.uuidString ?? "account")-\(message)" }
}
extension ReviewRow {
  var validationMessage: String? {
    guard enabled else { return nil }
    if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "请补充资产名称" }
    guard let value = Money.parse(amount), value >= 0 else { return "持有金额需为有效的非负金额，最多两位小数" }
    if !gain.isEmpty && Money.parse(gain) == nil { return "收益格式不正确，亏损请填负数" }
    if useCost {
      guard let value = Money.parse(cost), value >= 0 else { return "请填写有效的非负本金" }
    }
    return nil
  }
}
extension ReviewImage {
  var requiresAccount: Bool {
    rows.contains(where: \.enabled) && account.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }
  var problems: [ImportProblem] {
    var result: [ImportProblem] = []
    if isPensionDetails, rows.contains(where: \.enabled) {
      let total = Money.parse(pensionTotal)
      let cash = Money.parse(pensionCash)
      if total == nil || total! < 0 || cash == nil || cash! < 0 || (!pensionGain.isEmpty && Money.parse(pensionGain) == nil) {
        result.append(ImportProblem(image: id, row: nil, message: "请核对养老金账户总额、收益与余额"))
      } else if cash! + rows.filter(\.enabled).reduce(0, { $0 + (Money.parse($1.amount) ?? 0) }) > total! {
        result.append(ImportProblem(image: id, row: nil, message: "养老金明细之和超过账户总额，请核对"))
      }
    }
    for row in rows {
      if let message = row.validationMessage {
        result.append(ImportProblem(image: id, row: row.id, message: "\(row.name.isEmpty ? "未命名资产" : row.name)：\(message)"))
      }
    }
    return result
  }
}
extension ImportSession {
  var problems: [ImportProblem] { images.flatMap(\.problems) }
  var selectedCount: Int { images.reduce(0) { $0 + $1.rows.filter(\.enabled).count } }
  var missingAccounts: Int { images.filter(\.requiresAccount).count }
  var canCommit: Bool { !busy && reviewed && selectedCount > 0 && problems.isEmpty }
  func fillMissingAccounts(_ account: String) {
    let value = account.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty else { return }
    for i in images.indices where images[i].requiresAccount { images[i].account = value }
    reviewed = false
    issue = ""
  }
}
