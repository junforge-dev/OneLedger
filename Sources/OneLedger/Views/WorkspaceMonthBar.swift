import LedgerCore
import SwiftUI

/// One month context for every asset page, including analysis and the family view.
struct WorkspaceMonthBar: View {
  @Bindable var store: LedgerStore
  let family: Bool
  let showsScreenshots: Bool
  @State private var screenshots = false
  private var count: Int {
    store.owner.map { store.ledger.screenshots(owner: $0, month: store.assetMonth).count } ?? 0
  }
  var body: some View {
    let imageCount = !family && showsScreenshots ? count : 0
    HStack(spacing: 16) {
      Label(family ? "家庭" : store.scopeName, systemImage: family ? "person.2" : "book.closed")
        .font(LedgerTypography.context.weight(.medium)).foregroundStyle(Palette.muted)
        .lineLimit(1).truncationMode(.middle)
      Divider().frame(height: 20)
      MonthSelector(selection: $store.assetMonth,
        earliest: store.ledger.valuations.map { String($0.date.prefix(7)) }.min() ?? store.assetMonth)
      Spacer(minLength: 0)
      if !family && showsScreenshots {
        Button(imageCount == 0 ? "导入截图" : "资产截图 · \(imageCount) 张", systemImage: "photo.on.rectangle") {
          screenshots = true
        }.buttonStyle(LedgerButtonStyle()).fixedSize()
      }
    }.padding(.horizontal, 24).padding(.vertical, 9)
      .background(Palette.surface.opacity(0.8))
      .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
      .sheet(isPresented: $screenshots) {
        if let owner = store.owner {
          MonthlyScreenshotsView(store: store, owner: owner, month: store.assetMonth)
        }
      }
  }
}
