import LedgerCore
import SwiftUI

struct LoanMonthlyHistoryView: View {
  let person: String
  let borrowed: Bool
  let category: String
  let history: LoanMonthlyHistory
  @Environment(\.dismiss) private var dismiss
  @State private var showAll = false

  init(person: String, snapshots: [LoanSnapshot], borrowed: Bool, on date: String, category: String = "") {
    self.person = person
    self.borrowed = borrowed
    self.category = category
    history = LoanMonthlyHistory(snapshots: snapshots, person: person,
      direction: borrowed ? .borrowed : .lent, on: date)
  }

  var body: some View {
    let periods = history.periods(all: showAll)
    VStack(spacing: 0) {
      HStack(spacing: 20) {
        Text(person + " · " + category + "月度还款").font(.title2.weight(.semibold))
        Spacer()
        LedgerSegments(title: "月份范围", selection: $showAll,
          options: [(false, "最近及未来"), (true, "全部")]).frame(width: 240)
        Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
      }.padding(24)
      Divider()
      VStack(alignment: .leading, spacing: 14) {
        HStack(alignment: .firstTextBaseline) {
          if let first = periods.first, let last = periods.last {
            Text(first.month + " 至 " + last.month).foregroundStyle(.secondary)
          }
          Spacer()
          Text("本范围合计").foregroundStyle(.secondary)
          Text(Money.format(periods.reduce(0) { $0 + $1.total }))
            .font(.system(size: 24, weight: .semibold)).foregroundStyle(Palette.accent)
        }.font(.body).monospacedDigit()
        if history.hasInterestProjection {
          Text("随借随还利息按当前约定预测至 " + history.projectionEndMonth)
            .font(.callout).foregroundStyle(.secondary)
        }
        if history.hasCallablePrincipal {
          Text("随借随还本金按实际归还月份显示")
            .font(.callout).foregroundStyle(.secondary)
        }
        MonthlyHistoryColumns {
          Text("月份")
          Text("本金")
          Text("利息 / 手续费")
          Text(borrowed ? "应还合计" : "应收合计")
        }.font(.callout).foregroundStyle(.secondary).padding(.horizontal, 14)
      }.padding(24)
      Divider()
      ScrollView {
        LazyVStack(spacing: 0) {
          if periods.isEmpty {
            Text("暂无有日期的还款安排").font(.body).foregroundStyle(.secondary).padding(40)
          }
          ForEach(periods, id: \.month) { period in
            LoanMonthlyHistoryRow(period: period, current: period.month == history.currentMonth)
            Divider().opacity(0.45)
          }
        }.padding(.horizontal, 24).padding(.bottom, 24)
      }
    }.frame(width: 940, height: 740).buttonStyle(LedgerButtonStyle())
  }
}

private struct LoanMonthlyHistoryRow: View {
  let period: LoanDuePeriod
  let current: Bool
  @State private var expanded = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Button {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { expanded.toggle() }
      } label: {
        MonthlyHistoryColumns(chevron: period.items.isEmpty ? nil : (expanded ? "chevron.down" : "chevron.right")) {
          HStack(spacing: 8) {
            Text(period.month).fontWeight(current ? .semibold : .medium)
            if current { Text("本月").foregroundStyle(Palette.accent) }
          }
          Text(Money.format(period.principal))
          Text(Money.format(period.interest))
          Text(Money.format(period.total)).font(.system(size: 19, weight: .semibold))
            .foregroundStyle(current ? Palette.accent : .primary)
        }.font(.body).monospacedDigit().padding(14)
          .background(current ? Palette.accent.opacity(0.055) : .clear, in: RoundedRectangle(cornerRadius: 8))
          .contentShape(Rectangle())
      }.buttonStyle(.plain).disabled(period.items.isEmpty)
        .accessibilityValue(expanded ? "已展开" : "已折叠")
      if expanded {
        VStack(alignment: .leading, spacing: 14) {
          ForEach(period.items) { item in
            VStack(alignment: .leading, spacing: 8) {
              Text(item.contract).font(.callout).foregroundStyle(.secondary)
              MonthlyHistoryColumns {
                VStack(alignment: .leading, spacing: 3) {
                  Text(item.date)
                  if item.installment < 0 {
                    Text(item.totalInstallments == 1 ? "提前归还" : "已登记还本")
                  } else {
                    Text("第 \(item.installment) 期" + (item.totalInstallments.map { " / 共 \($0) 期" } ?? ""))
                  }
                }
                Text(Money.format(item.principal))
                Text(Money.format(item.interest))
                Text(Money.format(item.total)).fontWeight(.semibold)
              }.font(.callout).monospacedDigit()
            }
            if item.id != period.items.last?.id { Divider() }
          }
        }.padding(14).background(Color.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 8))
          .padding(.bottom, 14)
      }
    }
  }
}

/// Identical column widths for headers, monthly totals, and expanded contract rows.
private struct MonthlyHistoryColumns<A: View, B: View, C: View, D: View>: View {
  var chevron: String? = nil
  @ViewBuilder let content: () -> TupleView<(A, B, C, D)>
  var body: some View {
    let columns = content().value
    HStack(spacing: 18) {
      columns.0.frame(maxWidth: .infinity, alignment: .leading)
      columns.1.frame(width: 160, alignment: .trailing)
      columns.2.frame(width: 160, alignment: .trailing)
      columns.3.frame(width: 180, alignment: .trailing)
      Group {
        if let chevron { Image(systemName: chevron).font(.system(size: 12, weight: .semibold)) }
        else { Color.clear }
      }.frame(width: 14, height: 16).foregroundStyle(.secondary)
    }
  }
}
