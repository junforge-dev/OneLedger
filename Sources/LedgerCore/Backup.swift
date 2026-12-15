import CryptoKit
import Foundation

/// A portable archive containing both the ledger and its referenced originals.
public struct LedgerBackup: Codable {
  public var ledger: Ledger
  public var images: [String: Data]
  public var classificationSettings: Data? = nil

  public init(ledger: Ledger, images: [String: Data]) {
    self.ledger = ledger
    self.images = images
  }

  public func validate() throws {
    try ledger.validate()
    if let settings = classificationSettings {
      guard settings.count < 1_000_000,
        let object = try JSONSerialization.jsonObject(with: settings) as? [String: Any],
        object["online"] is Bool, object["keywords"] is [String: String] else {
        throw LedgerError.invalid("备份中的分类设置无效")
      }
    }
    guard Set(images.keys) == Set(ledger.sources.map(\.file)) else {
      throw LedgerError.invalid("备份原图缺失或包含未关联图片，未更改当前账本")
    }
    for source in ledger.sources {
      guard let data = images[source.file], Self.hash(data) == source.id else {
        throw LedgerError.invalid("备份原图校验失败，未更改当前账本")
      }
    }
  }

  public static func hash(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  public static func capture(_ ledger: Ledger, folder: URL) throws -> LedgerBackup {
    try ledger.validate()
    var images: [String: Data] = [:]
    for source in ledger.sources {
      images[source.file] = try Data(
        contentsOf: folder.appendingPathComponent("Originals").appendingPathComponent(source.file))
    }
    var backup = LedgerBackup(ledger: ledger, images: images)
    let settingsURL = folder.appendingPathComponent("Classification.json")
    if FileManager.default.fileExists(atPath: settingsURL.path) { backup.classificationSettings = try Data(contentsOf: settingsURL) }
    try backup.validate()
    return backup
  }

  public func write(to url: URL) throws {
    try validate()
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    try encoder.encode(self).write(to: url, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
  }

  public static func read(from url: URL) throws -> LedgerBackup {
    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
    guard size <= 500_000_000 else { throw LedgerError.invalid("备份文件超过 500 MB") }
    let backup = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    try backup.validate()
    return backup
  }

  /// Invalid archives fail before any current data is touched. Content-addressed
  /// originals are immutable, so a failed database write cannot alter old images.
  public func restore(to database: Database, current: Ledger, folder: URL) throws -> URL {
    try validate()
    let originals = folder.appendingPathComponent("Originals", isDirectory: true)
    try FileManager.default.createDirectory(at: originals, withIntermediateDirectories: true)
    for (name, bytes) in images {
      let destination = originals.appendingPathComponent(name)
      if FileManager.default.fileExists(atPath: destination.path) {
        guard try Data(contentsOf: destination) == bytes else {
          throw LedgerError.invalid("本机存在同名但内容不同的原图，恢复已停止，当前账本未更改")
        }
      }
    }
    let safety = folder.appendingPathComponent("BeforeRestore-\(UUID().uuidString).oneledger")
    try Self.capture(current, folder: folder).write(to: safety)
    for (name, bytes) in images {
      let destination = originals.appendingPathComponent(name)
      if !FileManager.default.fileExists(atPath: destination.path) {
        try bytes.write(to: destination, options: .atomic)
      }
    }
    let settingsURL = folder.appendingPathComponent("Classification.json")
    let oldSettings = try? Data(contentsOf: settingsURL)
    do {
      if let classificationSettings { try classificationSettings.write(to: settingsURL, options: .atomic) }
      try database.save(ledger)
    } catch {
      if classificationSettings != nil {
        if let oldSettings { try? oldSettings.write(to: settingsURL, options: .atomic) }
        else { try? FileManager.default.removeItem(at: settingsURL) }
      }
      throw error
    }
    return safety
  }
}
