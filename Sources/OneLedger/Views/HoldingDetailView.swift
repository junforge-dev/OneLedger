import LedgerCore
import SwiftUI

struct HoldingDetailView: View {
  let store: LedgerStore
  let asset: Asset
  var estimate: Valuation? = nil
  let edit: () -> Void
  let remove: () -> Void
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      HStack {
        Text("持仓详情").font(.title2.weight(.semibold))
        Spacer()
        Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      ScrollView {
        if let estimate {
          VStack(spacing: 14) {
            EstimateBanner(store: store, source: String(estimate.date.prefix(7)), onOpen: { dismiss() })
            Panel(asset.name, subtitle: asset.account) {
              HStack {
                Text("估值 " + estimate.date).foregroundStyle(.secondary)
                Spacer()
                MoneyLabel(value: estimate.value).font(LedgerTypography.recordAmount)
              }
              HStack {
                Text("持仓本金"); MoneyLabel(value: estimate.holdingCost)
                Spacer()
                Text("持仓收益"); GainLabel(value: estimate.gain)
              }
              if !estimate.userNote.isEmpty { Text(estimate.userNote) }
            }
          }
        } else {
          AssetRow(store: store, asset: asset, edit: edit, remove: remove)
        }
      }
    }.padding(24).frame(width: 720, height: 380)
      .buttonStyle(LedgerButtonStyle()).disclosureGroupStyle(LedgerDisclosureStyle())
  }
}

struct GainLabel: View {
  let value: Int64?
  var body: some View {
    Text(value.map { ($0 > 0 ? "+" : "") + Money.format($0) } ?? "待补充")
      .monospacedDigit().foregroundStyle(Palette.gain(value))
  }
}
