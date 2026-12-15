import Foundation
import SQLite3

public final class Database {
  private var db: OpaquePointer?
  public let url: URL
  public init(url: URL) throws {
    self.url = url
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o700], ofItemAtPath: url.deletingLastPathComponent().path)
    guard sqlite3_open(url.path, &db) == SQLITE_OK else { throw LedgerError.invalid("无法打开本地数据库") }
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    try exec(
      "PRAGMA journal_mode=WAL; PRAGMA synchronous=FULL; CREATE TABLE IF NOT EXISTS ledger (id INTEGER PRIMARY KEY CHECK(id=1), json BLOB NOT NULL);"
    )
  }
  deinit { sqlite3_close(db) }
  private func exec(_ sql: String) throws {
    guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
      throw LedgerError.invalid(String(cString: sqlite3_errmsg(db)))
    }
  }
  public func load() throws -> Ledger {
    var stmt: OpaquePointer?
    defer { sqlite3_finalize(stmt) }
    guard sqlite3_prepare_v2(db, "SELECT json FROM ledger WHERE id=1", -1, &stmt, nil) == SQLITE_OK
    else { throw LedgerError.invalid("数据库读取失败") }
    let result = sqlite3_step(stmt)
    if result == SQLITE_DONE {
      // Persist the initial book identity before any import draft is created.
      // Otherwise reopening an empty ledger generates a different owner UUID.
      let ledger = Ledger()
      try save(ledger)
      return ledger
    }
    guard result == SQLITE_ROW, let bytes = sqlite3_column_blob(stmt, 0) else {
      throw LedgerError.invalid("数据库内容无法读取")
    }
    let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(stmt, 0)))
    let ledger = try JSONDecoder().decode(Ledger.self, from: data)
    try ledger.validate()
    return ledger
  }
  public func save(_ ledger: Ledger) throws {
    try ledger.validate()
    let data = try JSONEncoder().encode(ledger)
    var stmt: OpaquePointer?
    defer { sqlite3_finalize(stmt) }
    guard
      sqlite3_prepare_v2(
        db,
        "INSERT INTO ledger(id,json) VALUES(1,?) ON CONFLICT(id) DO UPDATE SET json=excluded.json",
        -1, &stmt, nil) == SQLITE_OK
    else { throw LedgerError.invalid("无法准备保存") }
    _ = data.withUnsafeBytes {
      sqlite3_bind_blob(
        stmt, 1, $0.baseAddress, Int32(data.count),
        unsafeBitCast(-1, to: sqlite3_destructor_type.self))
    }
    guard sqlite3_step(stmt) == SQLITE_DONE else { throw LedgerError.invalid("保存失败，请检查剩余磁盘空间") }
  }
}
