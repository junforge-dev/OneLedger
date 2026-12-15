import LedgerCore
import SwiftUI

struct AssetRegistrationView: View {
  let store: LedgerStore
  let reported: [UUID: Valuation]
  let open: (AssetKind) -> Void
  static let kinds: [AssetKind] = [.fund, .cash, .pension, .gold, .other]

  var body: some View {
    let assets = Dictionary(grouping: store.assets, by: \.kind)
    let sections = Self.kinds.filter { kind in
      [.fund, .cash, .pension].contains(kind) || assets[kind]?.contains { reported[$0.id] != nil } == true
    }
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 12) { tiles(sections, assets: assets) }
        .frame(minWidth: CGFloat(sections.count) * 170 - 12)
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12),
        count: sections.count == 4 ? 2 : 3), spacing: 12) {
        tiles(sections, assets: assets)
      }
    }
  }

  private func glyph(_ kind: AssetKind) -> LedgerGlyph {
    switch kind {
    case .fund: return LedgerGlyph(symbol: "chart.line.uptrend.xyaxis", tint: LedgerTheme.violet.color)
    case .cash: return LedgerGlyph(symbol: "banknote", tint: LedgerTheme.jade.color)
    case .pension: return LedgerGlyph(symbol: "leaf", tint: LedgerTheme.ocean.color)
    case .gold: return LedgerGlyph(symbol: "square.stack.3d.up", tint: LedgerTheme.amber.color)
    case .other: return LedgerGlyph(symbol: "shippingbox", tint: Palette.muted)
    case .debt: return LedgerGlyph(symbol: "creditcard", tint: Palette.payable)
    }
  }

  private func tiles(_ sections: [AssetKind], assets: [AssetKind: [Asset]]) -> some View {
    ForEach(sections, id: \.self) { kind in
      let values = (assets[kind] ?? []).compactMap { reported[$0.id] }
      Button { open(kind) } label: {
        VStack(alignment: .leading, spacing: 7) {
          HStack {
            glyph(kind)
            Text(kind.rawValue).font(LedgerTypography.context.weight(.medium))
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.muted)
          }
          Text(values.isEmpty ? "未登记" : Money.format(values.reduce(0) { $0 + $1.value }))
            .font(LedgerTypography.groupAmount).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
            .foregroundStyle(values.isEmpty ? Palette.muted : Palette.ink)
          if let first = values.first, !first.date.hasPrefix(store.assetMonth) {
            Label("沿用 " + first.date.prefix(7), systemImage: "clock.arrow.circlepath")
              .foregroundStyle(Palette.accent)
          } else {
            Text(values.isEmpty ? "去登记" : "已登记 \(values.count) 项").foregroundStyle(Palette.muted)
          }
        }.font(LedgerTypography.context).padding(15).ledgerCard().contentShape(Rectangle())
      }.buttonStyle(LedgerTileStyle())
    }
  }
}
