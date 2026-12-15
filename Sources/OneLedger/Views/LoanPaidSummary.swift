import LedgerCore
import SwiftUI

struct LoanPaidSummary: View {
  let snapshot: LoanSnapshot
  var compact = false
  var body: some View {
    if snapshot.paidTotal > 0 {
      HStack(spacing: 10) {
        Text(LoanWording.paidTitle(snapshot.loan))
        Text(Money.format(snapshot.paidTotal)).font(.system(size: 14, weight: .medium))
        if !compact {
        Spacer(minLength: 10)
        Text("本金 " + Money.format(snapshot.paidPrincipal) + " · "
          + (snapshot.loan.creditCard == nil ? "利息 " : "手续费 ") + Money.format(snapshot.paidInterest))
        }
      }.font(LedgerTypography.context).foregroundStyle(.secondary).monospacedDigit()

    }
  }
}
