import LedgerCore
import SwiftUI

struct LoanForecastView: View {
  let store: LedgerStore
  let snapshots: [LoanSnapshot]
  let wording: LoanWording
  private var loans: [Loan] { snapshots.map(\.loan) }
  let forecast: LoanForecast
  let borrowed: Bool
  @State private var detail: LoanForecastDetail?
  private var verb: String { borrowed ? "还" : "收" }
  private var total: (principal: Int64, interest: Int64) {
    snapshots.filter { !$0.loan.isArchived }.reduce((principal: 0, interest: 0)) { sum, snapshot in
      let due = snapshot.balance
      return (sum.principal + due.principal, sum.interest + due.interest)
    }
  }
  var body: some View {
    let total = total
    let current = borrowed ? forecast.current : LoanPlan.month(forecast.current.month, snapshots: snapshots)
    let next = borrowed ? forecast.next : LoanPlan.month(forecast.next.month, snapshots: snapshots)
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 14) {
        LoanSummaryTile(title: borrowed ? "本月待还" : "本月应收", amount: current.total,
          symbol: borrowed ? "arrow.up.right" : "arrow.down.left",
          detail: borrowed ? LoanWording.monthNote(forecast, borrowed: true) : forecast.current.month, tint: borrowed ? Palette.payable : Palette.receivable) { detail = .current }
        LoanSummaryTile(title: borrowed ? "下月待还" : "下月应收", amount: next.total, symbol: "calendar",
          detail: forecast.next.month, tint: borrowed ? Palette.payable : Palette.receivable) { detail = .next }
        LoanSummaryTile(title: wording.totalTitle(borrowed: borrowed), amount: total.principal + (borrowed ? 0 : total.interest), symbol: "sum",
          detail: borrowed ? wording.scope : "含应计利息 " + Money.format(total.interest), tint: Palette.accent)
      }
      HStack(spacing: 16) {
        Button("应\(verb)款明细", systemImage: "list.bullet.rectangle") { detail = .scheduled }
          .buttonStyle(LedgerButtonStyle())
        if !forecast.unscheduled.isEmpty {
          Button("随借随还 " + Money.format(forecast.unscheduled.reduce(0) { $0 + $1.total })) { detail = .unscheduled }
            .buttonStyle(.plain).foregroundStyle(Palette.accent)
        }
        Spacer(minLength: 0)
      }.font(.callout)
    }.sheet(item: $detail) { selection in
      switch selection {
      case .current, .next:
        OverviewMonthDetails(period: selection == .current ? current : next,
          title: borrowed ? "待还款明细" : "应收款明细", borrowed: borrowed)
      case .scheduled, .unscheduled:
        LoanForecastDetailsView(store: store, loans: loans, borrowed: borrowed, initialDetail: selection)
      }
    }
  }

}

struct LoanSummaryTile: View {
  let title: String
  let amount: Int64
  let symbol: String
  let detail: String
  var tint: Color = .primary
  var action: (() -> Void)? = nil
  var body: some View {
    Group {
      if let action { Button(action: action) { content }.buttonStyle(LedgerTileStyle()) }
      else { content }
    }
  }
  private var content: some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack {
        LedgerGlyph(symbol: symbol, tint: tint)
        Text(title).font(LedgerTypography.context.weight(.medium)).foregroundStyle(Palette.ink)
        Spacer(minLength: 0)
        if action != nil { Image(systemName: "chevron.right").font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.muted) }
      }
      Text(Money.format(amount)).font(LedgerTypography.summaryAmount).foregroundStyle(tint)
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
      Text(detail).font(LedgerTypography.context).foregroundStyle(Palette.muted).lineLimit(1).minimumScaleFactor(0.78)
    }.padding(16).ledgerCard(tint: action == nil ? tint : nil)
      .contentShape(RoundedRectangle(cornerRadius: 12))
  }
}

enum LoanForecastDetail: String, Identifiable {
  case current, next, scheduled, unscheduled
  var id: String { rawValue }
}
