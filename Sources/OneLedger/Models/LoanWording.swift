import Foundation
import LedgerCore

struct LoanWording {
  let query: String
  let people: Set<String>
  let category: String?
  init(search: String, loans: [Loan], category: String? = nil) {
    self.category = category
    query = search.trimmingCharacters(in: .whitespacesAndNewlines)
    people = Set(loans.map { $0.person.trimmingCharacters(in: .whitespacesAndNewlines) })
  }
  var isSinglePerson: Bool { !query.isEmpty && people.count == 1 }
  func totalTitle(borrowed: Bool) -> String {
    if isSinglePerson { return borrowed ? "我共欠对方" : "对方共欠我" }
    if !query.isEmpty { return borrowed ? "我欠筛选对象" : "筛选结果共欠我" }
    if borrowed, let category { return category + "待还本金" }
    return borrowed ? "我共欠别人" : "外面共欠我"
  }
  var scope: String {
    if query.isEmpty { return "全部往来对象" }
    if isSinglePerson { return people.first! }
    return people.isEmpty ? "无匹配对象" : "筛选结果 · \(people.count) 位对象"
  }
  static func currentAmount(_ current: PendingLoanInstallment, borrowed: Bool, on date: String) -> String {
    if current.unscheduled { return borrowed ? "随时可还" : "随时可收" }
    if current.date == date { return borrowed ? "今日待还" : "今日待收" }
    if current.date < date { return borrowed ? "此前待还" : "待跟进收款" }
    return borrowed ? "下期待还" : "下期待收"
  }
  static func paidTitle(_ loan: Loan) -> String {
    if loan.creditCard != nil { return "累计已付本金及手续费" }
    return loan.direction == .lent ? "累计已收本息" : "累计已付本息"
  }
  static func monthNote(_ forecast: LoanForecast, borrowed: Bool) -> String {
    let carried = forecast.current.items.filter { $0.date < forecast.current.month + "-01" }.reduce(0) { $0 + $1.total }
    return carried > 0 ? "含以前月份未还 " + Money.format(carried) : forecast.current.month + " · 月内剩余应" + (borrowed ? "还" : "收")
  }
}
