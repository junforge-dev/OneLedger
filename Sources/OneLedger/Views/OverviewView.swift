import LedgerCore
import SwiftUI

struct OverviewView: View {
  let store: LedgerStore
  var allBooks = false
  var openBook: ((UUID) -> Void)? = nil
  var openAsset: ((AssetKind) -> Void)? = nil
  @State private var reviewing = false
  private var scope: UUID? { allBooks ? nil : store.owner }

  var body: some View {
    let cutoff = store.assetDate
    let values = store.reportedValues
    let hasAssets = store.ledger.assets.contains { (allBooks || $0.owner == scope) && values[$0.id] != nil }
    let loans = store.ledger.loans.filter { !$0.isArchived && (allBooks || $0.owner == scope) }
    let report = OverviewLoanMonth(snapshots: loans.map { store.loanCache.value(for: $0, on: cutoff) },
      on: cutoff, today: store.currentDay)
    let review = store.balanceReview(owner: scope)
    let totals = review.current
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 18) {
        HStack {
          PageTitle(title: allBooks ? "家庭总览" : "资产总览")
          if allBooks {
            Text("\(store.people.count) 个账本 · 只读").foregroundStyle(.secondary)
          }
          if !review.lines.isEmpty || !loans.isEmpty {
            Button {
              reviewing = true
            } label: {
              Label(review.pendingCount == 0 ? "余额核对" : "待核对 \(review.pendingCount) 项",
                systemImage: "checklist")
            }.buttonStyle(LedgerButtonStyle()).fixedSize().help("核对余额与净资产变动明细")
          }
          if !allBooks, let openAsset {
            Menu {
              ForEach(AssetRegistrationView.kinds, id: \.self) { kind in
                Button(kind.rawValue) { openAsset(kind) }
              }
            } label: {
              Label("录入资产", systemImage: "plus")
            }.menuStyle(.borderlessButton).fixedSize()
              .padding(.horizontal, 12).frame(height: 34).ledgerInputSurface(focused: false)
          }
        }
        if hasAssets || !loans.isEmpty {
          BalanceSummary(totals: totals, date: cutoff, change: review.netChange)
        }
        if let openAsset, !allBooks {
          AssetRegistrationView(store: store, reported: values, open: openAsset)
        }
        if allBooks { memberSummary }
        if !loans.isEmpty {
          MonthlyLoanOverview(report: report, allowsActions: !allBooks)
        }
        if !report.balances.isEmpty {
          CounterpartyBalancesTable(balances: report.balances, date: cutoff, allBooks: allBooks)
            .padding(18).ledgerCard()
        }
        if hasAssets || !loans.isEmpty {
          AssetTrendView(store: store, owner: scope)
          if totals.assets > 0 { AssetMixCharts(totals: totals, month: store.assetMonth) }
        } else if !allBooks {
          EmptyCard(title: "这个月还没有记录", detail: "选择上方资产类别开始登记。", icon: "tray")
        }
      }.padding(24)
    }.sheet(isPresented: $reviewing) {
      BalanceReviewSheet(store: store, family: allBooks, openBook: openBook)
    }
  }

  private var memberSummary: some View {
    Panel("各账本净资产") {
      ForEach(store.people) { person in
        let totals = store.ledger.totals(owner: person.id, on: store.assetDate)
        Button { openBook?(person.id) } label: {
          HStack(spacing: 12) {
            Image(systemName: "book.closed").foregroundStyle(Palette.accent)
            Text(person.name).font(LedgerTypography.name)
            Spacer()
            Text(Money.format(totals.net)).monospacedDigit().font(LedgerTypography.groupAmount)
            Image(systemName: "chevron.right").foregroundStyle(.secondary)
          }.padding(.horizontal, 6).frame(minHeight: 42).contentShape(Rectangle())
        }.buttonStyle(LedgerOptionButtonStyle())
      }
    }
  }
}

struct BalanceSummary: View {
  let totals: Totals
  let date: String
  var change: Int64? = nil
  var body: some View {
    HStack(spacing: 24) {
      VStack(alignment: .leading, spacing: 7) {
        HStack(spacing: 12) {
          Text("净资产").font(LedgerTypography.name)
          Text("截至 " + date).font(LedgerTypography.context).opacity(0.82)
        }
        Text(Money.format(totals.net))
          .font(.system(size: 36, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.54)
        if let change {
          Text("较上月末 " + signedBalance(change)).font(LedgerTypography.context).opacity(0.9)
            .lineLimit(1).minimumScaleFactor(0.75)
        }
      }.frame(maxWidth: .infinity, alignment: .leading).layoutPriority(1)
      Rectangle().fill(.white.opacity(0.22)).frame(width: 1, height: 48)
      balance("总资产", totals.assets)
      balance("总负债", totals.debt)
    }.monospacedDigit().foregroundStyle(.white)
      .padding(.horizontal, 24).padding(.vertical, 22)
      .background { BalanceBackdrop() }
  }

  private func balance(_ label: String, _ value: Int64) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(label).font(LedgerTypography.context.weight(.medium)).opacity(0.86)
      Text(Money.format(value)).font(LedgerTypography.groupAmount).lineLimit(1).minimumScaleFactor(0.58)
    }.frame(minWidth: 148, maxWidth: 216, alignment: .leading)
  }
}
