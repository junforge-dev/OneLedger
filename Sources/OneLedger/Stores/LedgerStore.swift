import Foundation
import LedgerCore
import Observation

@MainActor @Observable final class LedgerStore {
  var ledger = Ledger() {
    didSet {
      loanCache.retain(Set(ledger.loans.map(\.id)))
      assetCache.invalidate()
    }
  }
  @ObservationIgnored let loanCache = LoanSnapshotCache()
  @ObservationIgnored let assetCache = AssetSnapshotCache()
  private(set) var owner: UUID?
  private(set) var restoreRevision = 0
  var error: String?
  var ready = false
  var assetMonth = String(Day.today.prefix(7))
  var assetDate: String { min(Day.monthEnd(assetMonth), currentDay) }
  func assetValue(_ id: UUID) -> Valuation? { monthlyAssetSnapshot.values[id] }
  var currentDay = Day.today
  func refreshDay() {
    if currentDay != Day.today {
      if assetMonth == String(currentDay.prefix(7)) { assetMonth = String(Day.today.prefix(7)) }
      currentDay = Day.today
    }
  }
  let folder: URL
  private var database: Database?
  @ObservationIgnored lazy var classifier = FundClassifier(folder: folder)
  @ObservationIgnored private var importSessions: [String: ImportSession] = [:]
  var importSession: ImportSession { importSession(month: assetMonth) }
  func importSession(month: String) -> ImportSession {
    let owner = owner ?? people[0].id
    let key = "\(owner)|\(month)"
    if let existing = importSessions[key] { return existing }
    let session = ImportSession(owner: owner, classifier: classifier,
      categories: { [weak self] in self?.ledger.categories ?? [] },
      draft: ImportDraftStorage(folder: folder.appendingPathComponent("ImportDrafts"), owner: owner, month: month),
      date: Day.date(min(Day.monthEnd(month), currentDay)) ?? Date())
    importSessions[key] = session
    return session
  }
  func selectBook(_ id: UUID) {
    guard people.contains(where: { $0.id == id }) else { return }
    owner = id
    try? Data(id.uuidString.utf8).write(to: folder.appendingPathComponent("SelectedBook"), options: .atomic)
  }
  @discardableResult func addBook(_ name: String) -> Bool {
    do { try createBook(name); return true }
    catch { self.error = error.localizedDescription; return false }
  }
  func createBook(_ name: String) throws {
    let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty else { throw LedgerError.invalid("请填写账本名称") }
    let book = Person(name: value)
    try performUpdate { ledger in
      guard !ledger.people.contains(where: { $0.name == value }) else {
        throw LedgerError.invalid("已有同名账本，请使用其他名称")
      }
      ledger.people.append(book)
    }
    selectBook(book.id)
  }
  init(directory: URL? = nil) {
    if let directory { folder = directory }
    else if let path = ProcessInfo.processInfo.environment["ONELEDGER_DATA_DIR"] {
      folder = URL(fileURLWithPath: path)
    } else {
      folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("OneLedger", isDirectory: true)
    }
    do {
      let db = try Database(url: folder.appendingPathComponent("ledger.sqlite"))
      ledger = try db.load()
      database = db
      let saved = try? String(contentsOf: folder.appendingPathComponent("SelectedBook"), encoding: .utf8)
      owner = ledger.people.first { $0.id.uuidString == saved }?.id ?? ledger.people[0].id
      ready = true
      ReceiptReminders.shared.synchronize(ledger) { [weak self] message in self?.error = message }
    } catch { self.error = error.localizedDescription }
  }
  var people: [Person] { ledger.people }
  var scopeName: String { owner.flatMap { id in people.first { $0.id == id }?.name } ?? "我的账本" }
  func name(_ id: UUID) -> String { people.first { $0.id == id }?.name ?? "未知成员" }
  var assets: [Asset] { ledger.assets.filter { owner == nil || $0.owner == owner } }
  var loans: [Loan] {
    ledger.loans.filter { owner == nil || $0.owner == owner }.sorted { $0.start > $1.start }
  }
  var totals: Totals { ledger.totals(owner: owner, on: assetDate) }
  @discardableResult func update(_ change: (inout Ledger) throws -> Void) -> Bool {
    do {
      try performUpdate(change)
      return true
    } catch {
      self.error = error.localizedDescription
      return false
    }
  }
  /// Editors handle errors inline; ordinary page actions retain the global alert via update().
  func performUpdate(_ change: (inout Ledger) throws -> Void) throws {
    guard ready, let db = database else { throw LedgerError.invalid("数据库尚未加载，已阻止写入") }
    var next = ledger
    try change(&next)
    try db.save(next)
    ledger = next
    ReceiptReminders.shared.synchronize(ledger) { [weak self] message in self?.error = message }
  }
  func deleteAsset(_ id: UUID) {
    update { l in
      l.assets.removeAll { $0.id == id }
      l.valuations.removeAll { $0.asset == id }
      l.flows.removeAll { $0.asset == id }
      l.confirmations.removeAll { $0.asset == id }
      l.pensionSnapshots?.removeAll { $0.asset == id }
      l.pensionMovements?.removeAll { $0.asset == id }
    }
  }
  func sourceURL(_ hash: String) -> URL? {
    ledger.sources.first { $0.id == hash }.map {
      folder.appendingPathComponent("Originals").appendingPathComponent($0.file)
    }
  }
  func backup(to url: URL) throws {
    try LedgerBackup.capture(ledger, folder: folder).write(to: url)
  }
  func matchesSavedLedger(_ baseline: Data) throws -> Bool {
    guard ready, let database else { throw LedgerError.invalid("数据库不可用") }
    return try LedgerExcel.fingerprint(ledger) == baseline && LedgerExcel.fingerprint(database.load()) == baseline
  }
  @discardableResult func restore(from url: URL) throws -> URL {
    try restore(try LedgerBackup.read(from: url), matching: LedgerExcel.fingerprint(ledger))
  }
  @discardableResult func restore(_ backup: LedgerBackup, matching baseline: Data) throws -> URL {
    guard let db = database, try matchesSavedLedger(baseline) else {
      throw LedgerError.invalid("账本已变化，请重新核对备份后再恢复")
    }
    let safety = try backup.restore(to: db, current: ledger, folder: folder)
    ledger = backup.ledger
    if let data = backup.classificationSettings,
      let preferences = try? JSONDecoder().decode(FundClassifier.Preferences.self, from: data) { classifier.preferences = preferences }
    ReceiptReminders.shared.synchronize(ledger) { [weak self] message in self?.error = message }
    for session in importSessions.values { session.retirePreservingDraft() }
    importSessions = [:]
    selectBook(people[0].id)
    restoreRevision += 1
    return safety
  }
}
