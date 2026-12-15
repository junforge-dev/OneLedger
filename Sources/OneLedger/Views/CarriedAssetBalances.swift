import LedgerCore
import SwiftUI

/// Prior estimates are read-only here; the month's editors only receive actual records.
struct CarriedAssetBalances<Empty: View>: View {
  let store: LedgerStore
  let kind: AssetKind
  @ViewBuilder var empty: () -> Empty
  var body: some View {
    let index = store.reportedValues
    let rows = store.assets.filter { $0.kind == kind }.compactMap { asset in
      index[asset.id].map { (asset, $0) }
    }.sorted { $0.1.value > $1.1.value }
    if let source = rows.first.map({ String($0.1.date.prefix(7)) }), source < store.assetMonth {
      EstimateBanner(store: store, source: source)
      Panel(kind.rawValue, subtitle: Money.format(rows.reduce(0) { $0 + $1.1.value })) {
        ForEach(rows, id: \.0.id) { asset, value in
          HStack {
            Text(asset.name); Text(asset.account).foregroundStyle(.secondary)
            Spacer(); MoneyLabel(value: value.value)
          }
        }
      }
    } else { empty() }
  }
}

struct EstimateBanner: View {
  let store: LedgerStore
  let source: String
  var onOpen: () -> Void = {}

  var body: some View {
    HStack(spacing: 10) {
      Label("沿用 " + source + " 估值", systemImage: "clock.arrow.circlepath")
        .font(.body.weight(.medium)).foregroundStyle(Palette.accent)
      Text(store.assetMonth + " 尚未登记").foregroundStyle(.secondary)
      Spacer()
      Button("查看 " + source) {
        onOpen()
        store.assetMonth = source
      }.buttonStyle(LedgerButtonStyle())
    }.padding(.horizontal, 14).padding(.vertical, 8)
      .background(Palette.accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
  }
}
