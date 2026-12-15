import LedgerCore
import SwiftUI

/// Combines all of a person's contracts into one amount to collect each month.
struct LoanPersonMonthlyPlan: View {
  let items: [LoanDue]

  var body: some View {
    let grouped = Dictionary(grouping: items, by: { $0.collectionMonth ?? String($0.date.prefix(7)) })
    let months = grouped.keys.sorted().map { LoanDuePeriod(month: $0, items: grouped[$0] ?? []) }
    VStack(alignment: .leading, spacing: 10) {
      Text("每月应收合计").font(.callout.weight(.semibold))
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 12)], spacing: 10) {
        ForEach(months, id: \.month) { month in
          VStack(alignment: .leading, spacing: 6) {
            HStack {
              Text(month.month).font(.callout).foregroundStyle(.secondary)
              Spacer(minLength: 8)
              Text(Money.format(month.total)).font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Palette.accent).lineLimit(1).minimumScaleFactor(0.7)
            }
            Text("本金 " + Money.format(month.principal) + " · 利息 " + Money.format(month.interest))
              .font(.callout).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
          }.monospacedDigit().padding(12)
            .background(Palette.accent.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityElement(children: .combine)
        }
      }
    }
  }
}
