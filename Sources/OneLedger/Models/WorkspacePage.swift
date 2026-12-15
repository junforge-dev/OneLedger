import Foundation

enum Page: String, CaseIterable, Identifiable {
  case overview = "资产总览"
  case funds = "基金持仓"
  case categories = "基金分类"
  case accounts = "现金与实物"
  case loans = "借出管理"
  case debts = "借入与负债"
  case pension = "个人养老金"
  case monthly = "月度分析"
  case members = "家庭总览"
  var id: String { rawValue }
  var usesMonth: Bool { [.overview, .funds, .pension, .accounts, .monthly, .members].contains(self) }
  var icon: String {
    switch self {
    case .overview: return "square.grid.2x2"
    case .funds: return "chart.line.uptrend.xyaxis"
    case .categories: return "square.stack.3d.up"
    case .accounts: return "banknote"
    case .loans: return "arrow.left.arrow.right"
    case .debts: return "creditcard"
    case .pension: return "leaf"
    case .monthly: return "chart.bar.xaxis"
    case .members: return "person.2"
    }
  }
}
