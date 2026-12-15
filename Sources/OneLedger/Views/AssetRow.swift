import LedgerCore
import SwiftUI

struct AssetRow: View {
  let store: LedgerStore
  let asset: Asset
  let edit: () -> Void
  let remove: () -> Void
  var summarized = false
  @State private var history = false
  @State private var flow = false
  @State private var preview: ScreenshotPreviewItem?
  var body: some View {
    let historyValues = store.ledger.valuations.filter { $0.asset == asset.id }
    Panel(summarized ? asset.account : asset.name, subtitle: summarized ? nil : asset.account) {
      if let v = store.assetValue(asset.id) {
        if summarized {
          HStack(spacing: 12) {
            Text(asset.category).foregroundStyle(Palette.category(asset.category))
            if !asset.code.isEmpty { Text(asset.code) }
            Spacer()
            Text((asset.kind == .debt ? "记录于 " : "估值 ") + v.date)
          }.font(.caption).foregroundStyle(.secondary)
        } else {
          VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
              if asset.kind == .fund {
                Text(asset.category).foregroundStyle(Palette.category(asset.category))
                if !asset.code.isEmpty { Text(asset.code) }
              }
              Spacer()
              Text((asset.kind == .debt ? "记录于 " : "估值 ") + v.date)
            }.font(LedgerTypography.context).foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 24) {
              VStack(alignment: .leading, spacing: 6) {
                Text(asset.kind == .debt ? "未还金额" : "持有金额").font(LedgerTypography.context).foregroundStyle(.secondary)
                Text(Money.format(v.value)).font(LedgerTypography.recordAmount).monospacedDigit()
              }.frame(maxWidth: .infinity, alignment: .leading)
              if asset.kind == .fund || asset.kind == .pension {
                VStack(alignment: .trailing, spacing: 6) {
                  Text("持仓本金").font(LedgerTypography.context).foregroundStyle(.secondary)
                  MoneyLabel(value: v.holdingCost).font(.system(size: 17, weight: .medium))
                }
                VStack(alignment: .trailing, spacing: 6) {
                  Text("持仓收益").font(LedgerTypography.context).foregroundStyle(.secondary)
                  GainLabel(value: v.gain).font(.system(size: 17, weight: .medium))
                }
              }
            }
          }
        }
        if let card = asset.creditCardAccount {
          HStack(spacing: 20) {
            if let day = card.statementDay { Text("出账日 · 每月 \(day) 日") }
            if let day = card.repaymentDay { Text("还款日 · 每月 \(day) 日") }
          }.font(.callout).foregroundStyle(.secondary)
        }
        if asset.kind != .fund, let pending = v.pending, pending > 0 {
          Label("买入中 \(Money.format(pending)) · 已含在金额中与否需核对", systemImage: "clock").font(.caption)
            .foregroundStyle(.orange)
        }
        if !v.userNote.isEmpty { Text(v.userNote).font(LedgerTypography.context).foregroundStyle(.secondary) }
        if let holdings = v.screenshotHoldings, holdings.count > 1 {
          Text("截图持仓明细 · \(holdings.count) 份累计").font(.callout.weight(.medium))
          ForEach(holdings, id: \.source) { holding in
            let screenshot = store.ledger.screenshots(owner: asset.owner, month: store.assetMonth).first { $0.source == holding.source }
            HStack {
              Button(screenshot?.note.isEmpty == false ? screenshot!.note : "查看原图 · " + holding.date, systemImage: "photo") {
                showOriginal(holding.source)
              }.buttonStyle(.plain).foregroundStyle(Palette.accent)
              Spacer()
              Text(Money.format(holding.value)).monospacedDigit()
              GainLabel(value: holding.gain).frame(width: 100, alignment: .trailing)
            }.font(.callout)
          }
        }
        if historyValues.count > 1 {
          DisclosureGroup(asset.kind == .debt ? "余额记录" : "历史估值", isExpanded: $history) {
            if history {
            ForEach(historyValues.sorted { $0.date > $1.date }) { snapshot in
              HStack {
                Text(snapshot.date)
                Spacer()
                Text(Money.format(snapshot.value))
                if asset.kind == .fund || asset.kind == .pension {
                  Text("本金").foregroundStyle(.secondary)
                  MoneyLabel(value: snapshot.holdingCost)
                  Text("收益").foregroundStyle(.secondary)
                  MoneyLabel(value: snapshot.gain)
                }
              }.font(.callout).padding(.vertical, 4)
            }
            }
          }
        }
        HStack {
          Spacer()
          if asset.kind == .fund {
            Button("编辑", systemImage: "pencil", action: edit)
            Button("查看原图", systemImage: "photo") {
              if let source = originalSource(v) { showOriginal(source) }
            }.disabled(originalSource(v) == nil)
            Button("删除本月记录", role: .destructive, action: remove).foregroundStyle(.red)
          } else {
            RecordActions(label: asset.name + "的更多操作", actions: recordActions(v))
          }
        }
      }
    }.sheet(isPresented: $flow) { FlowEditor(store: store, asset: asset) }
      .sheet(item: $preview) { ScreenshotFullPreview(item: $0) }
  }
  private func originalSource(_ value: Valuation) -> String? {
    ([value.source].compactMap { $0 } + (value.screenshotHoldings ?? []).map(\.source))
      .first { store.sourceURL($0) != nil }
  }
  private func showOriginal(_ source: String) {
    guard let url = store.sourceURL(source) else { return }
    preview = ScreenshotPreviewItem(url: url, title: asset.name + " · 原图")
  }
  private func recordActions(_ value: Valuation) -> [RecordAction] {
    var actions = [RecordAction(title: "编辑信息", icon: "pencil", action: edit)]
    if asset.kind == .pension {
      actions.append(RecordAction(title: "资金流水", icon: "arrow.left.arrow.right") { flow = true })
    }
    if let source = originalSource(value) {
      actions.append(RecordAction(title: "查看原图", icon: "photo") { showOriginal(source) })
    }
    actions.append(RecordAction(title: "删除本月记录", icon: "trash", destructive: true, action: remove))
    return actions
  }
}
