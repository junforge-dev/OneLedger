import Charts
import LedgerCore
import SwiftUI

struct LoanForecastDetailsView: View {
  let store: LedgerStore
  let loans: [Loan]
  let borrowed: Bool
  let initialDetail: LoanForecastDetail
  @Environment(\.dismiss) private var dismiss
  @State private var range: LoanForecastRange = .twelveMonths
  @State private var details: Loan?
  @State private var collapsedPeople: Set<String> = []
  private var verb: String { borrowed ? "还" : "收" }
  private var title: String {
    (initialDetail == .unscheduled ? "随借随还" : "") + "应" + verb + "款明细"
  }
  var body: some View {
    let ids = Set(loans.map(\.id))
    let snapshots = store.loans.filter { ids.contains($0.id) }.map { store.loanSnapshot($0) }
    let history = Dictionary(grouping: snapshots, by: { $0.loan.person.trimmingCharacters(in: .whitespacesAndNewlines) })
    let forecast = LoanForecast(snapshots: snapshots, direction: borrowed ? .borrowed : .lent, on: store.currentDay)
    let periods = initialDetail == .scheduled
      ? LoanPlan(snapshots: snapshots, forecast: forecast, borrowed: borrowed).periods(range) : []
    let allItems = initialDetail == .unscheduled ? forecast.unscheduled : periods.flatMap(\.items)
    let groups = LoanDueGroup.grouping(allItems)
    let current = Dictionary(allItems.filter(\.isCurrent).map { ($0.loan, $0) }, uniquingKeysWith: { first, _ in first })
    VStack(spacing: 0) {
      HStack {
        Text(title).font(.title2.weight(.semibold))
        Spacer()
        if initialDetail == .scheduled {
          LedgerSegments(title: "明细范围", selection: $range,
            options: [(.twelveMonths, "未来 12 个月"), (.all, "全部")]).frame(width: 230)
        }
        Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
      }.padding(20)
      Divider()
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 20) {
          if initialDetail == .scheduled && !periods.isEmpty {
            HStack {
              Text((periods.first?.month ?? "") + " 至 " + (periods.last?.month ?? ""))
                .foregroundStyle(.secondary)
              Spacer()
              Text((borrowed ? "待还" : "应收") + "合计 " + Money.format(periods.reduce(0) { $0 + $1.total })).fontWeight(.semibold)
            }.font(.callout).monospacedDigit()
            if periods.contains(where: { !$0.items.isEmpty }) {
              Chart(periods, id: \.month) { period in
                BarMark(x: .value("月份", period.month), y: .value("本金", Double(period.principal) / 100))
                  .foregroundStyle(by: .value("项目", "本金"))
                BarMark(x: .value("月份", period.month), y: .value("利息", Double(period.interest) / 100))
                  .foregroundStyle(by: .value("项目", borrowed ? "利息 / 手续费" : "利息"))
              }.chartForegroundStyleScale(["本金": borrowed ? Color.orange : .blue, (borrowed ? "利息 / 手续费" : "利息"): Color.purple])
                .chartScrollableAxes(.horizontal).chartXVisibleDomain(length: 12)
                .ledgerAmountAxis().frame(height: 140)
                .ledgerHover(periods.map { ChartHoverItem($0.month, [("本金", $0.principal), ("利息 / 手续费", $0.interest), ("合计", $0.total)]) })
            }
          }
          if groups.isEmpty {
            EmptyCard(title: "暂无应\(verb)款项", detail: "可在借贷详情中查看完整计划。")
          }
          ForEach(groups) { group in
            VStack(alignment: .leading, spacing: 12) {
              LoanPeriodHeader(group: group, borrowed: borrowed, collapsed: $collapsedPeople)
              if !collapsedPeople.contains(group.person) {
                if !borrowed && initialDetail == .scheduled {
                  LoanPersonMonthlyPlan(items: group.items)
                }
                ForEach(group.contracts) { contract in
                  LoanForecastContractView(contract: contract, borrowed: borrowed,
                    remainingPrincipal: history[group.person]?.first { $0.loan.id == contract.loan }?.balance.principal,
                    unscheduled: initialDetail == .unscheduled, current: current[contract.loan], showDetails: {
                      details = store.loans.first { $0.id == contract.loan }
                    })
                }
              }
            }.padding(18).background(.background, in: RoundedRectangle(cornerRadius: 12))
              .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.06)))
          }
        }.padding(24)
      }
    }.frame(minWidth: 860, idealWidth: 1000, minHeight: 600, idealHeight: 760)
      .buttonStyle(LedgerButtonStyle())
      .sheet(item: $details) { LoanDetailView(store: store, original: $0) }
  }
}

struct LoanInstallmentSelection: Identifiable {
  let loan: Loan
  let number: Int
  var id: String { "\(loan.id)|\(number)" }
}
