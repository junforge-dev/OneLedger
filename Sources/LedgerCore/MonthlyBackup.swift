import Foundation

/// Complete, restorable snapshots organized by the month they were created.
public enum MonthlyBackup {
  @discardableResult
  public static func write(_ backup: LedgerBackup, to drive: URL, day: String = Day.today) throws -> URL {
    guard Day.date(day) != nil else { throw LedgerError.invalid("备份日期无效") }
    let files = FileManager.default
    let attributes = try drive.resourceValues(forKeys: [.isDirectoryKey])
    guard attributes.isDirectory == true else { throw LedgerError.invalid("备份位置不是文件夹") }
    try backup.validate()
    let folder = drive.appendingPathComponent("OneLedger/Backups", isDirectory: true)
      .appendingPathComponent(String(day.prefix(7)), isDirectory: true)
    try files.createDirectory(at: folder, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    let identifier = UUID().uuidString
    let destination = folder.appendingPathComponent("OneLedger-\(day)-\(identifier).oneledger")
    let temporary = folder.appendingPathComponent(".\(identifier).partial")
    defer { try? files.removeItem(at: temporary) }
    try backup.write(to: temporary)
    _ = try LedgerBackup.read(from: temporary)
    try files.moveItem(at: temporary, to: destination)
    return destination
  }
}
