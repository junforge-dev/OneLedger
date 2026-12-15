import LedgerCore
import SwiftUI

/// Month-only control for credit card and historical debt balances.
struct AssetMonthBar: View {
  @Bindable var store: LedgerStore
  var body: some View {
    HStack {
      MonthSelector(selection: $store.assetMonth,
        earliest: store.ledger.valuations.map { String($0.date.prefix(7)) }.min() ?? store.assetMonth)
      Spacer()
    }
  }
}
