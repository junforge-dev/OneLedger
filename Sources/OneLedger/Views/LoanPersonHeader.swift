import LedgerCore
import SwiftUI

/// All summary information remains visible when the person's contracts are collapsed.
struct LoanPersonHeader: View {
  let person: String
  let totals: LoanPersonTotals
  let borrowed: Bool
  let status: LoanRecordStatus
  let expanded: Bool
  let toggle: () -> Void
  @State private var hovered = false

  var body: some View {
    Button(action: toggle) {
      VStack(alignment: .leading, spacing: 14) {
        HStack(alignment: .center, spacing: 12) {
          let tint = borrowed ? Palette.payable : Palette.receivable
          Text(String(person.prefix(1))).font(.system(size: 17, weight: .semibold))
            .foregroundStyle(tint).frame(width: 40, height: 40)
            .background(tint.opacity(0.10), in: Circle()).accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
              Text(person).font(.system(size: 17, weight: .semibold)).foregroundStyle(.primary).lineLimit(2)
              Text("\(totals.count) 笔")
                .font(.callout).foregroundStyle(Palette.muted)
            }
            if !borrowed && status != .archived && status != .settled {
              Text("截至今日共欠 " + Money.format(totals.remainingPrincipal + totals.accruedInterest))
                .font(.callout.weight(.medium)).foregroundStyle(Palette.muted)
            }
          }
          Spacer(minLength: 12)
          mainAmount
          LedgerChevron(expanded: expanded).frame(width: 24, height: 24)
            .background(Palette.accent.opacity(0.07), in: Circle())
        }
        if status == .active || status == .overdue {
          metricsPanel
        }
      }.monospacedDigit().padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.accent.opacity(hovered ? 0.055 : 0), in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
    }.buttonStyle(.plain).onHover { hovered = $0 }
      .accessibilityLabel(person + "的借贷汇总")
      .accessibilityValue(accessibleSummary)
      .accessibilityHint("点击整行" + (expanded ? "折叠" : "展开") + "借贷记录")

  }

  @ViewBuilder private var mainAmount: some View {
    if totals.archivedCount == totals.count {
      Text("已归档 · 不计入统计").font(.callout).foregroundStyle(Palette.muted)
    } else if status == .settled {
      VStack(alignment: .trailing, spacing: 4) {
        Text(borrowed ? "累计已付本息" : "累计已收本息").font(.callout).foregroundStyle(Palette.muted)
        Text(Money.format(totals.paidTotal)).font(LedgerTypography.groupAmount)
        if totals.paidInterest > 0 {
          Text((totals.includesFees ? "利息及手续费 " : "利息 ") + Money.format(totals.paidInterest))
            .font(.callout).foregroundStyle(Palette.muted)
        }
      }
    } else {
      VStack(alignment: .trailing, spacing: 4) {
        Text(borrowed ? "剩余本金" : "本月应收合计")
          .font(.callout).foregroundStyle(Palette.muted)
        Text(Money.format(borrowed ? totals.remainingPrincipal : totals.scheduledMonth.total)).font(LedgerTypography.recordAmount).foregroundStyle(borrowed ? Palette.payable : Palette.receivable).lineLimit(1).minimumScaleFactor(0.8)
        if !borrowed {
          Text("本金 " + Money.format(totals.scheduledMonth.principal) + " · 利息 " + Money.format(totals.scheduledMonth.interest))
            .font(LedgerTypography.context).foregroundStyle(Palette.muted)
        }
      }
    }
  }

  private var metricsPanel: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 16) { summaryMetrics }
        .frame(minWidth: borrowed && totals.paidInterest == 0 ? 480 : 600)
      LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
        alignment: .leading, spacing: 14) { summaryMetrics }
    }.padding(12)
      .background(Palette.canvas.opacity(0.76), in: RoundedRectangle(cornerRadius: 10))
  }

  @ViewBuilder private var summaryMetrics: some View {
    if borrowed {
      metric("借入总额", amount: totals.originalPrincipal)
      metric("本月应还合计", amount: totals.scheduledMonth.total, emphasized: true)
    }
    if !borrowed {
      metric("剩余本金", amount: totals.remainingPrincipal)
      metric("应计未收利息", amount: totals.accruedInterest)
      metric("累计已赚利息", amount: totals.earnedInterest)
    }
    metric(borrowed ? "累计已付本息" : "累计已收本息", amount: totals.paidTotal)
    if borrowed && totals.paidInterest > 0 {
      metric(totals.includesFees ? "其中已付利息 / 手续费" : "其中已付利息", amount: totals.paidInterest)
    }
  }

  private var accessibleSummary: String {
    if totals.archivedCount == totals.count {
      return (expanded ? "已展开" : "已折叠") + "，已归档，不计入统计"
    }
    if status == .settled {
      return (expanded ? "已展开" : "已折叠") + "，已结清，" + (borrowed ? "累计已付本息 " : "累计已收本息 ") + Money.format(totals.paidTotal)
    }
    let values = [expanded ? "已展开" : "已折叠",
      "剩余本金 " + Money.format(totals.remainingPrincipal),
      borrowed ? "借入总额 " + Money.format(totals.originalPrincipal) + "，本月应还合计 " + Money.format(totals.scheduledMonth.total) : "",
      (borrowed ? "累计已付 " : "累计已收 ") + Money.format(totals.paidTotal),
      borrowed ? "已付利息及手续费 " + Money.format(totals.paidInterest) : "本月应收合计 " + Money.format(totals.scheduledMonth.total),
      borrowed ? "" : "本月本金 " + Money.format(totals.scheduledMonth.principal) + "，本月利息 " + Money.format(totals.scheduledMonth.interest),
      borrowed ? "" : "应计未收利息 " + Money.format(totals.accruedInterest),
      borrowed ? "" : "累计已赚利息 " + Money.format(totals.earnedInterest)]
    return values.filter { !$0.isEmpty }.joined(separator: "，")
  }

  private func metric(_ title: String, amount: Int64, emphasized: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(LedgerTypography.context).foregroundStyle(Palette.muted)
      Text(Money.format(amount)).font(.system(size: 16, weight: .semibold))
        .foregroundStyle(emphasized ? Palette.payable : .primary).lineLimit(1).minimumScaleFactor(0.85)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct LoanRemainingPrincipal: View {
  let snapshot: LoanSnapshot
  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Text(snapshot.loan.isArchived ? "归档时本金" : "剩余本金").font(LedgerTypography.context).foregroundStyle(Palette.muted)
      Text(Money.format(snapshot.balance.principal)).font(LedgerTypography.groupAmount).monospacedDigit()
      if snapshot.loan.direction == .lent {
        Text((snapshot.loan.isArchived ? "· 归档时利息 " : "· 应计未收利息 ") + Money.format(snapshot.balance.interest))
          .font(LedgerTypography.context).foregroundStyle(Palette.muted)
      }
      if snapshot.loan.start > snapshot.date {
        Text("尚未起息").font(LedgerTypography.context).foregroundStyle(Palette.muted)
      }
    }
  }
}
