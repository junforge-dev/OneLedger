import Foundation
import LedgerCore

struct ImportDraft: Codable {
  var owner: UUID
  var month: String
  var date: Date
  var images: [ReviewImage]
  var selected: UUID?
}

struct ImportDraftStorage {
  let folder: URL
  let owner: UUID
  let month: String
  private var file: URL { folder.appendingPathComponent("\(owner)-\(month).json") }
  func load() throws -> ImportDraft? {
    guard FileManager.default.fileExists(atPath: file.path) else { return nil }
    let draft = try JSONDecoder().decode(ImportDraft.self, from: Data(contentsOf: file))
    guard draft.owner == owner, draft.month == month, draft.date.ledgerDay.hasPrefix(month + "-"),
      draft.images.allSatisfy({ FileManager.default.fileExists(atPath: $0.url.path) }) else {
      throw LedgerError.invalid("截图核对草稿不完整，请重新选择图片")
    }
    return draft
  }
  func save(_ draft: ImportDraft) throws {
    guard draft.owner == owner, draft.month == month else { throw LedgerError.invalid("截图草稿归属不一致") }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    if draft.images.isEmpty {
      if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
      return
    }
    var stored = draft
    for index in stored.images.indices {
      let image = stored.images[index]
      let destination = folder.appendingPathComponent(image.parsed.document.hash + "." + image.url.pathExtension)
      if !FileManager.default.fileExists(atPath: destination.path) {
        let data = try Data(contentsOf: image.url)
        guard LedgerBackup.hash(data) == image.parsed.document.hash else {
          throw LedgerError.invalid("草稿原图已变更，请重新选择图片")
        }
        try data.write(to: destination, options: .atomic)
      }
      stored.images[index].url = destination
    }
    try JSONEncoder().encode(stored).write(to: file, options: .atomic)
  }
}
