import LedgerCore
import SwiftUI

struct ImportChangesView: View {
  let store: LedgerStore
  let images: [ReviewImage]
  let owner: UUID
  let date: String
  private var plan: Result<ImportPlan, Error> { Result { try store.prepareImport(images, owner: owner, date: date) } }
  var body: some View {
    switch plan {
    case .failure(let error):
      Label(error.localizedDescription, systemImage: "exclamationmark.circle").foregroundStyle(.orange)
    case .success(let plan):
      Panel("本月更新预览 · \(plan.added) 项更新，\(plan.duplicates) 项重复", subtitle: "不同原图的基金持仓累计") {
        ForEach(plan.reminders, id: \.self) { reminder in
          Label(reminder, systemImage: "exclamationmark.circle").font(.callout).foregroundStyle(.orange)
        }
        VStack(spacing: 0) {
          ForEach(plan.ledger.valuations.filter { value in
            value.date.hasPrefix(String(date.prefix(7)) + "-") && !store.ledger.valuations.contains(value)
          }) { value in
            if let asset = plan.ledger.assets.first(where: { $0.id == value.asset && $0.owner == owner }) {
              let old = store.ledger.valuation(asset.id, in: String(date.prefix(7)), on: Day.monthEnd(String(date.prefix(7))))
              HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                  Text(asset.name).lineLimit(2)
                  Text(asset.account).font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Text(old.map { Money.format($0.value) } ?? "未登记").foregroundStyle(.secondary).monospacedDigit()
                Image(systemName: "arrow.right").foregroundStyle(.secondary)
                Text(Money.format(value.value)).monospacedDigit()
              }.font(.callout).padding(.vertical, 10)
              Divider()
            }
          }
        }
      }
    }
  }
}
