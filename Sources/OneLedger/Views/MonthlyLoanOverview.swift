import LedgerCore
import SwiftUI

struct MonthlyLoanOverview: View {
  let report: OverviewLoanMonth
  var allowsActions = true
  @State private var showing: LoanDirection?

  var body: some View {
    HStack(spacing: 14) {
      tile(.lent)
      tile(.borrowed)
    }.sheet(item: $showing) { direction in
      OverviewMonthDetails(period: direction == .borrowed ? report.payable : report.receivable,
        title: direction == .lent ? "应收款明细" : report.historical ? "应还款明细" : "待还款明细", borrowed: direction == .borrowed)
    }
  }

  private func tile(_ direction: LoanDirection) -> some View {
    let borrowed = direction == .borrowed
    let period = borrowed ? report.payable : report.receivable
    let carried = borrowed && period.items.contains { $0.date < period.month + "-01" }
    return LoanSummaryTile(title: report.title(borrowed: borrowed), amount: period.total,
      symbol: borrowed ? "arrow.up.right" : "arrow.down.left",
      detail: carried ? "含往月待还" : "本金 " + Money.format(period.principal) + (borrowed ? " · 利息及费用 " : " · 利息 ") + Money.format(period.interest),
      tint: borrowed ? Palette.payable : Palette.receivable,
      action: allowsActions ? { showing = direction } : nil)
  }
}

struct OverviewMonthDetails: View {
  let period: LoanDuePeriod
  let title: String
  let borrowed: Bool
  @State private var collapsed: Set<String> = []
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text(title).font(.title2.weight(.semibold))
        Text(period.month).foregroundStyle(.secondary)
        Spacer()
        Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      HStack(spacing: 18) {
        Text("合计 " + Money.format(period.total)).font(LedgerTypography.recordAmount)
          .foregroundStyle(borrowed ? Palette.payable : Palette.receivable)
        Spacer()
        Text("本金 " + Money.format(period.principal))
        Text((borrowed ? "利息及费用 " : "利息 ") + Money.format(period.interest))
      }.monospacedDigit()
      Divider()
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 16) {
          if period.items.isEmpty { Text("该月没有对应款项").foregroundStyle(.secondary) }
          ForEach(LoanDueGroup.grouping(period.items)) { group in
            VStack(alignment: .leading, spacing: 10) {
              LoanPeriodHeader(group: group, borrowed: borrowed, collapsed: $collapsed)
              if !collapsed.contains(group.person) {
                ForEach(group.contracts) { contract in
                  LoanForecastContractView(contract: contract, borrowed: borrowed, unscheduled: false, current: nil)
                }
              }
            }.padding(16).background(.background, in: RoundedRectangle(cornerRadius: 12))
          }
        }
      }
    }.padding(22).frame(minWidth: 780, idealWidth: 860, minHeight: 430, idealHeight: 580)
  }
}

struct LoanPeriodHeader: View {
  let group: LoanDueGroup
  let borrowed: Bool
  @Binding var collapsed: Set<String>

  var body: some View {
    let hidden = collapsed.contains(group.person)
    Button {
      if hidden { collapsed.remove(group.person) }
      else { collapsed.insert(group.person) }
    } label: {
      HStack(spacing: 12) {
        Text(group.person).font(LedgerTypography.name)
        Text("\(group.loanCount) 笔" + (borrowed ? "借入" : "借出"))
          .font(LedgerTypography.context).foregroundStyle(.secondary)
        Spacer()
        Text(Money.format(group.total)).font(LedgerTypography.groupAmount).monospacedDigit()
          .foregroundStyle(borrowed ? Palette.payable : Palette.receivable)
        LedgerChevron(expanded: !hidden).frame(width: 18)
      }.frame(minHeight: 36).contentShape(Rectangle())
    }.buttonStyle(LedgerOptionButtonStyle()).accessibilityValue(hidden ? "已折叠" : "已展开")
  }
}
