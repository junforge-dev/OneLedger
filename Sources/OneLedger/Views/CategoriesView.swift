import Charts
import LedgerCore
import SwiftUI

struct CategoriesView: View {
  let store: LedgerStore
  @State private var selected = "纳斯达克"
  @State private var editing: Asset?
  var funds: [Asset] { store.assets.filter { $0.kind == .fund && store.assetValue($0.id) != nil } }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 24) {
        PageTitle(title: "基金分类")
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 16)], spacing: 16) {
          ForEach(store.ledger.categories, id: \.self) { c in
            let list = funds.filter { $0.category == c }
            let vs = list.compactMap { store.assetValue($0.id) }
            Button {
              selected = c
            } label: {
              VStack(alignment: .leading, spacing: 15) {
                HStack {
                  Circle().fill(Palette.category(c)).frame(width: 8, height: 8)
                  Text(c).font(.headline)
                  Spacer()
                  Text("\(list.count) 笔").font(.caption).foregroundStyle(.secondary)
                }
                Text(Money.format(vs.reduce(0, { $0 + $1.value }))).font(.title2.weight(.semibold))
                  .monospacedDigit()
                HStack {
                  Text("本金")
                  Spacer()
                  MoneyLabel(
                    value: !vs.isEmpty && vs.count == list.count && vs.allSatisfy { $0.holdingCost != nil }
                      ? vs.reduce(0, { $0 + ($1.holdingCost ?? 0) }) : nil)
                }
                HStack {
                  Text("持仓收益")
                  Spacer()
                  MoneyLabel(
                    value: !vs.isEmpty && vs.count == list.count && vs.allSatisfy { $0.gain != nil }
                      ? vs.reduce(0, { $0 + ($1.gain ?? 0) }) : nil)
                }
              }.padding(20).background(
                Palette.category(c).opacity(selected == c ? 0.17 : 0.07),
                in: RoundedRectangle(cornerRadius: 16)
              ).overlay(
                RoundedRectangle(cornerRadius: 16).stroke(
                  selected == c ? Palette.category(c) : .clear, lineWidth: 1.5))
            }.buttonStyle(.plain)
          }
        }
        Panel(selected + " · 持仓明细") {
          let list = funds.filter { $0.category == selected }
          if list.isEmpty { Text("该方向暂无持仓").foregroundStyle(.secondary) }
          ForEach(list) { a in
            HStack {
              VStack(alignment: .leading) {
                Text(a.name)
                Text(store.name(a.owner) + " · " + a.account).font(.caption).foregroundStyle(
                  .secondary)
              }
              Spacer()
              MoneyLabel(value: store.assetValue(a.id)?.value)
              Picker(
                "投资方向",
                selection: Binding(
                  get: { a.category },
                  set: { v in
                    store.update { l in
                      if let i = l.assets.firstIndex(where: { $0.id == a.id }) {
                        l.assets[i].category = v
                      }
                    }
                  })
              ) { ForEach(store.ledger.categories, id: \.self) { Text($0).tag($0) } }.labelsHidden()
                .frame(width: 130)
            }
          }
        }
      }.padding(24)
    }
  }
}
