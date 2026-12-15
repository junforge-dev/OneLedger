import XCTest
@testable import LedgerCore
@testable import OneLedger

final class WorkspaceReviewTests: XCTestCase {
  @MainActor func testCarriedFundDisplayIsScopedAndNeverBecomesAnEditableEntry() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let owner = try XCTUnwrap(store.owner)
    let other = Person(name: "另一账本")
    let first = Asset(owner: owner, account: "甲", name: "指数", kind: .fund)
    let second = Asset(owner: owner, account: "乙", name: "指数", kind: .fund)
    let debt = Asset(owner: owner, account: "丙", name: "账单", kind: .debt)
    let third = Asset(owner: other.id, account: "甲", name: "指数", kind: .fund)
    store.currentDay = "2026-12-12"
    store.assetMonth = "2026-11"
    try store.performUpdate {
      $0.people.append(other)
      $0.assets = [first, second, third, debt]
      $0.put(Valuation(asset: first.id, date: "2026-10-01", value: 10000))
      $0.put(Valuation(asset: second.id, date: "2026-10-31", value: 20000))
      $0.put(Valuation(asset: debt.id, date: "2026-10-01", value: 50000))
      $0.put(Valuation(asset: third.id, date: "2026-09-01", value: 60000))
      $0.put(Valuation(asset: first.id, date: "2026-12-01", value: 90000))
    }
    let original = try LedgerExcel.fingerprint(store.ledger)
    let display = store.displaySnapshot(for: .fund)
    XCTAssertEqual(display.month, "2026-10")
    XCTAssertEqual(display.values.count, 2)
    XCTAssertEqual(store.totals.funds, 30000)
    XCTAssertNil(store.assetValue(first.id))
    XCTAssertNil(store.displaySnapshot(for: .debt).values[debt.id])
    store.selectBook(other.id)
    XCTAssertEqual(store.displaySnapshot(for: .fund).month, "2026-09")
    XCTAssertEqual(store.totals.funds, 60000)
    store.selectBook(owner)
    XCTAssertEqual(try LedgerExcel.fingerprint(store.ledger), original)
    try store.performUpdate { $0.put(Valuation(asset: first.id, date: "2026-11-10", value: 35000)) }
    XCTAssertNil(store.displaySnapshot(for: .fund).values[second.id])
    XCTAssertEqual(store.totals.funds, 35000)
    try store.removeMonthlyAsset(first.id, month: "2026-11")
    XCTAssertEqual(store.displaySnapshot(for: .fund).month, "2026-10")
    XCTAssertEqual(store.totals.funds, 30000)
    XCTAssertEqual(AssetTrendView(store: store, owner: owner).months, ["2026-10", "2026-11"])
  }

  func testMonthlyPlanIncludesEarlierPaymentsAndCallableInterestButExcludesArchives() throws {
    let date = "2026-10-05", owner = UUID()
    func loan(_ day: String, direction: LoanDirection = .lent) -> Loan {
      Loan(owner: owner, person: "同一人", direction: direction, principal: 120_000, annualRate: 12,
        months: 3, method: .principal, start: "2026-09-" + day, firstDue: "2026-10-" + day)
    }
    var monthly = loan("04")
    monthly.onDemand = true; monthly.method = .interestOnly
    monthly.start = "2026-10-04"; monthly.firstDue = "2026-11-04"
    monthly.principal = 15_000_000; monthly.annualRate = 0; monthly.fixedMonthlyInterest = 300_000
    var archive = loan("11")
    archive.archivedOn = "2026-10-02"
    let snapshots = [loan("01"), loan("15"), monthly, archive, loan("01", direction: .borrowed),
      loan("15", direction: .borrowed)].map { LoanSnapshot(loan: $0, on: date) }
    let overview = OverviewLoanMonth(snapshots: snapshots, on: date, today: date)
    for borrowed in [true, false] {
      let forecast = LoanForecast(snapshots: snapshots, direction: borrowed ? .borrowed : .lent, on: date)
      let plan = LoanPlan(snapshots: snapshots, forecast: forecast, borrowed: borrowed)
      let current = borrowed ? forecast.current : LoanPlan.month(forecast.current.month, snapshots: snapshots)
      let next = borrowed ? forecast.next : LoanPlan.month(forecast.next.month, snapshots: snapshots)
      let months = plan.periods(.twelveMonths)
      XCTAssertEqual(months.count, 12)
      XCTAssertEqual(current.total, borrowed ? 41_200 : 382_400)
      XCTAssertEqual(current.total, borrowed ? overview.payable.total : overview.receivable.total)
      XCTAssertEqual(months.first?.total, current.total)
      XCTAssertEqual(months[1].total, next.total)
      XCTAssertEqual(plan.periods(.all).first?.total, current.total)
      let groups = LoanDueGroup.grouping(months.flatMap(\.items))
      XCTAssertEqual(groups.count, 1)
      XCTAssertEqual(groups[0].contracts.reduce(0) { $0 + $1.total }, months.reduce(0) { $0 + $1.total })
      if !borrowed {
        XCTAssertEqual(current.items.first { $0.loan == monthly.id }?.date, "2026-11-04")
        XCTAssertEqual(current.items.count, 3)
      }
    }
  }

  @MainActor func testRestoreDoesNotDiscardUncommittedScreenshotDrafts() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let url = folder.appendingPathComponent("draft.png")
    let bytes = Data("synthetic".utf8)
    try bytes.write(to: url)
    let image = ReviewImage(url: url, parsed: ParsedScreenshot(
      document: OCRDocument(hash: LedgerBackup.hash(bytes), boxes: []), rows: [], platform: "测试", warnings: []))
    let session = store.importSession
    session.images = [image]
    session.images[0].note = "核对中"
    let backup = try LedgerBackup.capture(store.ledger, folder: folder)
    try store.restore(backup, matching: LedgerExcel.fingerprint(store.ledger))
    session.discard()
    let recovered = try XCTUnwrap(store.importSession.images.first)
    XCTAssertEqual(recovered.note, "核对中")
    XCTAssertEqual(try Data(contentsOf: recovered.url), bytes)
    XCTAssertTrue(store.ledger.sources.isEmpty)
  }

  @MainActor func testRestoreUsesReviewedArchiveAndPreservesRecoverableCopy() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let url = folder.appendingPathComponent("sample.oneledger")
    try store.backup(to: url)
    let preview = try LedgerBackup.read(from: url)
    let stale = try LedgerExcel.fingerprint(store.ledger)
    try store.createBook("预览后新增")
    XCTAssertThrowsError(try store.restore(preview, matching: stale))
    XCTAssertEqual(store.people.count, 2)
    let baseline = try LedgerExcel.fingerprint(store.ledger)
    try store.backup(to: url)
    let safety = try store.restore(preview, matching: baseline)
    XCTAssertEqual(store.people.count, 1)
    XCTAssertEqual(try LedgerExcel.fingerprint(LedgerBackup.read(from: safety).ledger), baseline)
    try store.restore(from: safety)
    XCTAssertEqual(try LedgerExcel.fingerprint(store.ledger), baseline)
    let db = try Database(url: folder.appendingPathComponent("ledger.sqlite"))
    var updated = try db.load()
    updated.people.append(Person(name: "其他窗口更新"))
    try db.save(updated)
    XCTAssertThrowsError(try store.restore(preview, matching: baseline))
    XCTAssertEqual(try db.load().people.count, 3)
  }
}
