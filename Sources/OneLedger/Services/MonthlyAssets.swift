import Foundation
import LedgerCore

extension LedgerStore {
  func removeMonthlyAsset(_ id: UUID, month: String) throws {
    guard let asset = ledger.assets.first(where: { $0.id == id && $0.owner == owner }),
      month.count == 7, Day.date(month + "-01") != nil else {
      throw LedgerError.invalid("请选择当前账本中的资产与有效月份")
    }
    try performUpdate { next in
      for image in next.screenshots(owner: asset.owner, month: month) { next.registerScreenshot(image) }
      next.valuations.removeAll { $0.asset == id && $0.date.hasPrefix(month + "-") }
      next.pensionSnapshots?.removeAll { $0.asset == id && $0.date.hasPrefix(month + "-") }
      next.confirmations.removeAll { $0.asset == id && $0.month == month }
    }
  }
}
