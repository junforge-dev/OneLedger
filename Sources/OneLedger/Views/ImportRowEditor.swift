import LedgerCore
import SwiftUI

struct ReviewRowView: View {
  @Binding var row: ReviewRow
  let categories: [String]
  var pension = false
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        ReviewField("基金 / 资产名称") { TextField("完整名称", text: $row.name) }
        if !pension && row.kind == .fund { ReviewField("代码（可选）") { TextField("基金代码", text: $row.code) }.frame(width: 150) }
      }
      HStack(alignment: .bottom) {
        if !pension {
        LedgerChoice(title: "类型", selection: $row.kind, options: AssetKind.allCases.map { ($0, $0.rawValue) })
        if row.kind == .fund {
          LedgerChoice(title: "投资方向", selection: $row.category, options: Array(Set(categories + [row.category])).sorted().map { ($0, $0) })
        }
        }
        LedgerMoneyInput("金额（元）", text: $row.amount)
        if pension || row.kind == .fund || row.kind == .pension {
          LedgerMoneyInput("收益（元）", text: $row.gain)
        }
      }
      if !pension && (row.kind == .fund || row.kind == .pension) { HStack {
        Text("持仓本金").font(.callout).foregroundStyle(.secondary)
        if row.useCost {
          LedgerMoneyTextField("本金", text: $row.cost).frame(width: 160)
          WanAmountLabel(text: row.cost)
        } else {
          MoneyLabel(value: row.automaticCost)
          Text("金额 − 收益").font(.caption).foregroundStyle(.secondary)
        }
        Toggle("手动修改", isOn: $row.useCost)
        if row.kind != .fund, let p = row.pending {
          Text("买入中 " + Money.format(p)).font(.caption).foregroundStyle(.orange)
        }
        Spacer()
      }
      }
      if let issue = row.validationMessage {
        Label(issue, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.orange)
      }
      let warnings = row.warnings.filter { row.kind != .fund || !$0.contains("买入中") }
      if !warnings.isEmpty { Text(warnings.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
    }.textFieldStyle(LedgerTextFieldStyle()).padding(16)
  }
}
private struct ReviewField<Content: View>: View {
  let title: String
  @ViewBuilder let content: Content
  init(_ title: String, @ViewBuilder content: () -> Content) {
    self.title = title
    self.content = content()
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(.caption).foregroundStyle(.secondary)
      content
    }
  }
}
