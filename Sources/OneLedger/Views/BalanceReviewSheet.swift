import LedgerCore
import SwiftUI

private enum ReviewSection { case pending, balances, changes }

struct BalanceReviewSheet: View {
  let store: LedgerStore
  let family: Bool
  let openBook: ((UUID) -> Void)?
  @Environment(\.dismiss) private var dismiss
  @State private var section: ReviewSection
  @State private var search = ""
  @State private var editing: Asset?

  init(store: LedgerStore, family: Bool, openBook: ((UUID) -> Void)?) {
    self.store = store
    self.family = family
    self.openBook = openBook
    let report = store.balanceReview(owner: family ? nil : store.owner)
    _section = State(initialValue: report.pendingCount > 0 ? .pending :
      (report.previous == nil ? .balances : .changes))
  }

  var body: some View {
    let report = store.balanceReview(owner: family ? nil : store.owner)
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        VStack(alignment: .leading, spacing: 5) {
          Text("余额核对").font(.title2.weight(.semibold))
          Text((family ? "家庭 · 全部账本" : store.scopeName) + " · 截至 " + report.date)
            .foregroundStyle(.secondary).lineLimit(1)
        }
        Spacer()
        if let change = report.netChange {
          VStack(alignment: .trailing, spacing: 5) {
            Text("净资产较上月末").font(LedgerTypography.context).foregroundStyle(.secondary)
            Text(signedBalance(change)).font(LedgerTypography.groupAmount).monospacedDigit()
          }
        }
      }
      HStack {
        Picker("查看", selection: $section) {
          Text("待核对 \(report.pendingCount)").tag(ReviewSection.pending)
          Text("全部 \(report.lines.count)").tag(ReviewSection.balances)
          Text("变动明细").tag(ReviewSection.changes)
        }.pickerStyle(.segmented).labelsHidden().frame(width: 350)
        Spacer()
        if section != .changes {
          LedgerSearchField(text: $search, placeholder: family ? "账本、账户或名称" : "账户、名称或代码")
            .frame(width: 228)
        }
      }.frame(height: 35)
      if section == .changes {
        BalanceChanges(report: report)
      } else {
        balanceList(report)
      }
      HStack(spacing: 18) {
        Text(section == .changes
          ? "按总览余额比较。负债减少会增加净资产，余额变化不代表投资收益。"
          : "“沿用”已计入总览。上次有余额、本月缺少记录的项目可能未计入。清仓请登记零余额。")
          .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        Button("完成") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(LedgerButtonStyle())
      }.frame(minHeight: 40)
    }.padding(24).frame(width: 836, height: 556).background(Palette.canvas)
      .sheet(item: $editing) { asset in
        AssetEditor(store: store, kind: asset.kind, asset: asset)
      }
  }

  private func balanceList(_ report: BalanceReview) -> some View {
    let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
    let lines = report.lines.filter { line in
      guard section == .balances || line.status.pending else { return false }
      return query.isEmpty || [line.ownerName, line.asset.account, line.asset.name, line.asset.code,
        line.asset.kind.rawValue, line.status.rawValue].contains { $0.localizedCaseInsensitiveContains(query) }
    }
    return VStack(spacing: 0) {
      if lines.isEmpty {
        ContentUnavailableView(query.isEmpty ? (section == .pending ? "没有待核对的余额" : "没有可比较的余额") : "没有匹配的记录",
          systemImage: query.isEmpty ? "checkmark.circle" : "magnifyingglass",
          description: Text(query.isEmpty ? "核对基于本月流水与上月末的资产记录。" : "试试其他关键词。"))
      } else {
        HStack(spacing: 12) {
          Text("资产 / 账户").frame(maxWidth: .infinity, alignment: .leading)
          Text("上月末余额").frame(width: 148, alignment: .trailing)
          Text("总览计入").frame(width: 148, alignment: .trailing)
          Text("状态").frame(width: 94)
          Text("操作").frame(width: 84)
        }.font(LedgerTypography.context).foregroundStyle(.secondary).padding(.vertical, 12)
        Divider()
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(lines) { line in
              HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                  Text(line.asset.name).font(.body.weight(.medium))
                  Text([family ? line.ownerName : "", line.asset.account, line.asset.kind.rawValue, line.asset.code]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.callout).foregroundStyle(.secondary)
                }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                  .help([line.ownerName, line.asset.account, line.asset.name, line.asset.code].joined(separator: " "))
                value(line.previous)
                value(line.current)
                Text(line.status.rawValue).font(.callout.weight(.medium)).lineLimit(1)
                  .foregroundStyle(line.status.pending ? Palette.payable : Palette.muted).frame(width: 94)
                Group {
                  if family {
                    Button("看账本") { dismiss(); openBook?(line.asset.owner) }
                  } else if line.status.pending {
                    Button("补登记") { editing = line.asset }
                  } else {
                    Text("—").foregroundStyle(.tertiary)
                  }
                }.buttonStyle(LedgerButtonStyle()).frame(width: 84)
              }.padding(.vertical, 11)
              Divider()
            }
          }
        }.id(section)
      }
    }.padding(.horizontal, 16).frame(maxWidth: .infinity, maxHeight: .infinity).ledgerCard()
  }

  private func value(_ valuation: Valuation?) -> some View {
    VStack(alignment: .trailing, spacing: 3) {
      Text(valuation.map { Money.format($0.value) } ?? "—")
      if let valuation { Text(valuation.date).font(.caption).foregroundStyle(.secondary) }
    }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.72).frame(width: 148, alignment: .trailing)
  }
}

private struct BalanceChanges: View {
  let report: BalanceReview
  var body: some View {
    VStack(spacing: 0) {
      if let previous = report.previous {
        row("类别", report.previousDate, report.date, "对净资产的影响")
          .font(LedgerTypography.context).foregroundStyle(.secondary)
        Divider()
        ForEach(report.changes) { change in
          row(change.id, Money.format(change.previous), Money.format(change.current),
            signedBalance(change.impact))
        }
        Divider()
        row("净资产", Money.format(previous.net), Money.format(report.current.net),
          signedBalance(report.current.net - previous.net)).font(.body.bold())
      } else {
        ContentUnavailableView("没有上月末余额", systemImage: "calendar",
          description: Text("有上月记录后，这里会显示各类余额对净资产变化的影响。"))
      }
    }.padding(.horizontal, 20).frame(maxWidth: .infinity, maxHeight: .infinity).ledgerCard()
  }

  private func row(_ title: String, _ previous: String, _ current: String, _ impact: String) -> some View {
    HStack(spacing: 14) {
      Text(title).frame(width: 118, alignment: .leading)
      Text(previous).frame(maxWidth: .infinity, alignment: .trailing)
      Text(current).frame(maxWidth: .infinity, alignment: .trailing)
      Text(impact).frame(maxWidth: .infinity, alignment: .trailing)
    }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).frame(maxHeight: .infinity)
  }
}

func signedBalance(_ amount: Int64) -> String {
  (amount > 0 ? "+" : "") + Money.format(amount)
}
