import Foundation
import LedgerCore

extension LedgerStore {
  func saveScreenshotNote(_ image: AssetScreenshot, note: String) throws {
    guard owner == image.owner else { throw LedgerError.invalid("账本已切换，请重新打开截图") }
    try performUpdate { ledger in
      guard ledger.screenshots(owner: image.owner, month: image.month).contains(where: { $0.id == image.id }) else {
        throw LedgerError.invalid("截图已删除")
      }
      ledger.registerScreenshot(image)
      guard let index = ledger.assetScreenshots?.firstIndex(where: { $0.id == image.id }) else { return }
      ledger.assetScreenshots?[index].note = note
    }
  }
  func deleteScreenshot(_ image: AssetScreenshot) throws {
    try deleteScreenshots([image])
  }
  /// Validate the complete selection and save once, so a stale or cross-book item cannot delete a partial batch.
  func deleteScreenshots(_ images: [AssetScreenshot]) throws {
    guard let first = images.first else { throw LedgerError.invalid("请选择要删除的截图") }
    guard owner == first.owner,
      images.allSatisfy({ $0.owner == first.owner && $0.month == first.month }),
      Set(images.map(\.id)).count == images.count else {
      throw LedgerError.invalid("请选择当前账本同一月份的截图")
    }
    try performUpdate { ledger in
      let available = ledger.screenshots(owner: first.owner, month: first.month)
      guard Set(images.map(\.id)).isSubset(of: Set(available.map(\.id))) else {
        throw LedgerError.invalid("部分截图已删除，请重新选择")
      }
      for existing in available { ledger.registerScreenshot(existing) }
      for image in images { try ledger.removeScreenshot(image) }
    }
  }
}
