import LedgerCore
import SwiftUI

struct CounterpartyBalancesTable: View {
  let balances: [CounterpartyBalance]
  let date: String
  var allBooks = false
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("往来本金").font(LedgerTypography.name)
        Spacer()
        Text("截至 " + date).font(LedgerTypography.context).foregroundStyle(Palette.muted)
      }
      HStack {
        Text("往来对象").frame(maxWidth: .infinity, alignment: .leading)
        Text(allBooks ? "应收本金" : "对方欠我").frame(width: 180, alignment: .trailing)
        Text(allBooks ? "应还本金" : "我欠对方").frame(width: 180, alignment: .trailing)
      }.font(LedgerTypography.context).foregroundStyle(Palette.muted)
      ForEach(balances) { balance in
        HStack(alignment: .top) {
          Text(balance.person).font(.system(size: 14, weight: .medium)).frame(maxWidth: .infinity, alignment: .leading)
          amount(balance.lentPrincipal, tint: Palette.receivable)
          amount(balance.borrowedPrincipal, tint: Palette.payable)
        }.padding(.vertical, 6)
        if balance.id != balances.last?.id { Divider() }
      }
    }
  }
  private func amount(_ principal: Int64, tint: Color) -> some View {
    Text(principal == 0 ? "—" : Money.format(principal))
      .font(.system(size: 17, weight: .semibold))
      .foregroundStyle(principal == 0 ? Color.secondary : tint)
      .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65).frame(width: 180, alignment: .trailing)
  }
}
