import LedgerCore
import SwiftUI

/// One contract's terms and remaining installments, within a person's forecast.
struct LoanForecastContractView: View {
  let contract: LoanDueContract
  let borrowed: Bool
  var remainingPrincipal: Int64? = nil
  let unscheduled: Bool
  let current: LoanDue?
  var showDetails: (() -> Void)? = nil
  private var verb: String { borrowed ? "应还" : "应收" }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Divider()
      HStack(alignment: .firstTextBaseline) {
        Text(contract.items.first?.contract ?? "").font(.callout).foregroundStyle(.secondary)
        Spacer()
        if let remainingPrincipal {
          Text("剩余本金 " + Money.format(remainingPrincipal)).font(.callout.weight(.semibold)).monospacedDigit()
        }
        if let showDetails { Button("查看详情", action: showDetails) }
      }
      if let current {
        HStack(spacing: 6) {
          Text(unscheduled ? "本金可随时归还" : current.date < Day.today ? "当前待\(borrowed ? "还" : "收")" : "下一期")
            .foregroundStyle(.secondary)
          if !unscheduled {
            Text(current.date).fontWeight(.semibold)
            Text("· " + periodLabel(current)).foregroundStyle(.secondary)
          }
        }.font(.callout).monospacedDigit()
      }
      HStack(spacing: 12) {
        Text(unscheduled ? "归还方式" : "到期日期 / 期数").frame(maxWidth: .infinity, alignment: .leading)
        Text(verb + "本金").frame(width: 120, alignment: .trailing)
        Text(borrowed ? "利息 / 手续费" : "应收利息").frame(width: 120, alignment: .trailing)
        Text(verb + "合计").frame(width: 130, alignment: .trailing)
      }.font(.caption).foregroundStyle(.secondary)
      ForEach(contract.items) { item in
        HStack(spacing: 12) {
          VStack(alignment: .leading, spacing: 4) {
            Text(unscheduled ? "随借随还" : item.date).fontWeight(item.isCurrent ? .semibold : .regular)
            if let month = item.collectionMonth, !item.date.hasPrefix(month) {
              Text("计入 " + month).font(.callout).foregroundStyle(Palette.accent)
            }
            HStack(spacing: 6) {
              if !unscheduled { Text(periodLabel(item)).foregroundStyle(.secondary) }
              if item.isCurrent && !unscheduled { Text("当前期").foregroundStyle(Palette.accent) }
            }.font(.caption)
          }.frame(maxWidth: .infinity, alignment: .leading)
          Text(Money.format(item.principal)).lineLimit(1).minimumScaleFactor(0.7).frame(width: 120, alignment: .trailing)
          Text(Money.format(item.interest)).lineLimit(1).minimumScaleFactor(0.7).frame(width: 120, alignment: .trailing)
          Text(Money.format(item.total)).font(.system(size: item.isCurrent ? 16 : 14, weight: item.isCurrent ? .semibold : .medium))
            .foregroundStyle(item.isCurrent ? Palette.accent : .primary).lineLimit(1).minimumScaleFactor(0.7).frame(width: 130, alignment: .trailing)
        }.font(.system(size: 14)).monospacedDigit().padding(.vertical, 8)
        if item.id != contract.items.last?.id { Divider().opacity(0.45) }
      }
    }
  }
  private func periodLabel(_ item: LoanDue) -> String {
    if item.installment < 0 { return "提前归还" }
    if let total = item.totalInstallments { return "第 \(item.installment) 期 / 共 \(total) 期" }
    return "第 \(item.installment) 期 · 每月\(borrowed ? "付息" : "收息")"
  }
}
