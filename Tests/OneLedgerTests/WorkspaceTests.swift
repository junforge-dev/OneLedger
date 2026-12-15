import XCTest
@testable import LedgerCore
@testable import OneLedger

final class WorkspaceTests: XCTestCase {
  func testReviewPrincipalUpdatesWhenAmountOrGainChanges() {
    var row = image().rows[0]
    XCTAssertEqual(row.automaticCost, 9000)
    row.gain = "-20"
    XCTAssertEqual(row.automaticCost, 12000)
    row.amount = "200"
    XCTAssertEqual(row.automaticCost, 22000)
    row.gain = ""
    XCTAssertNil(row.automaticCost)
  }
  func testFamilyScopeReturnsToBookPageAndExplicitBookOverview() {
    var navigation = WorkspaceNavigation()
    navigation.page = .loans
    navigation.showFamily()
    XCTAssertTrue(navigation.isFamily)
    navigation.showFamily()
    navigation.showBook()
    XCTAssertEqual(navigation.page, .loans)
    navigation.showFamily()
    navigation.showBook(overview: true)
    XCTAssertEqual(navigation.page, .overview)
    XCTAssertFalse(navigation.isFamily)
  }
  private func image(account: String = "") -> ReviewImage {
    let row = ImportRow(name: "测试基金A", kind: .fund, category: "科技", value: 10000,
                        gain: 1000, costCandidate: 9000, pending: nil, source: "test", warnings: [])
    let parsed = ParsedScreenshot(document: OCRDocument(hash: "test", boxes: []), rows: [row], platform: "待填写平台", warnings: [])
    var result = ReviewImage(url: URL(fileURLWithPath: "/private/tmp/not-a-real-screenshot.png"), parsed: parsed)
    result.account = account
    return result
  }
  @MainActor func testImportPreflightAndSafeBatchFill() async throws {
    let s = ImportSession(owner: UUID())
    s.images = [image(), image(account: "京东金融")]
    s.reviewed = true
    XCTAssertTrue(s.canCommit)
    XCTAssertEqual(s.missingAccounts, 1)
    s.fillMissingAccounts("  支付宝  ")
    XCTAssertEqual(s.images.map(\.account), ["支付宝", "京东金融"])
    XCTAssertFalse(s.reviewed)
    XCTAssertTrue(s.problems.isEmpty)
    s.reviewed = true
    XCTAssertTrue(s.canCommit)
    s.images[0].rows[0].amount = "12abc"
    XCTAssertFalse(s.canCommit)
    XCTAssertEqual(s.problems.first?.row, s.images[0].rows[0].id)
    s.images[0].rows[0].enabled = false
    XCTAssertTrue(s.canCommit)
  }
  @MainActor func testDisabledImageDoesNotRequireAccountOrReadFile() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    var skipped = image()
    skipped.rows[0].enabled = false
    XCTAssertTrue(skipped.problems.isEmpty)
    XCTAssertThrowsError(try store.commitImport([skipped], owner: store.people[0].id, date: "2026-09-30"))
    XCTAssertTrue(store.ledger.assets.isEmpty)
    XCTAssertTrue(store.ledger.sources.isEmpty)
  }
  @MainActor func testBookSwitchPersistsAndIsolatesDraftsAndAssets() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    store.assetMonth = "2026-09"
    let first = try XCTUnwrap(store.owner)
    let draft = store.importSession
    draft.images = [image(account: "支付宝")]
    XCTAssertTrue(store.addBook("太太的账本"))
    let second = try XCTUnwrap(store.owner)
    XCTAssertNotEqual(first, second)
    XCTAssertTrue(store.importSession.images.isEmpty)
    XCTAssertEqual(store.importSession.owner, second)
    let a = Asset(owner: first, account: "银行", name: "现金", kind: .cash)
    let b = Asset(owner: second, account: "银行", name: "现金", kind: .cash)
    XCTAssertTrue(store.update { l in
      l.assets = [a,b]
      l.put(Valuation(asset: a.id, date: "2026-09-01", value: 10000))
      l.put(Valuation(asset: b.id, date: "2026-09-01", value: 20000))
    })
    XCTAssertEqual(store.assets.map(\.id), [b.id])
    store.assetMonth = "2026-09"
    XCTAssertEqual(store.totals.assets, 20000)
    XCTAssertEqual(store.ledger.totals(on: "2026-09-30").assets, 30000)
    let reopened = LedgerStore(directory: folder)
    XCTAssertEqual(reopened.owner, second)
    store.selectBook(first)
    XCTAssertTrue(store.importSession === draft)
    XCTAssertEqual(store.importSession.images.count, 1)
    XCTAssertEqual(store.totals.assets, 10000)
    XCTAssertFalse(store.addBook("太太的账本"))
    XCTAssertEqual(store.owner, first)
  }
}

extension WorkspaceTests {
  @MainActor func testFundClassificationAndAmbiguousShareClasses() async throws {
    let data = Data("var r = [[\"000001\",\"\",\"测试科技A\",\"股票型\"],[\"000002\",\"\",\"测试科技C\",\"股票型\"]];".utf8)
    let funds = try FundCatalog.decode(data)
    XCTAssertNil(FundCatalog.match(code: "", name: "测试科技", in: funds))
    XCTAssertEqual(FundCatalog.match(code: "", name: "测试科技C", in: funds)?.code, "000002")
    XCTAssertEqual(FundCatalog.match(code: "000001", name: "截图截断", in: funds)?.name, "测试科技A")
    XCTAssertThrowsError(try FundCatalog.decode(Data("not a catalog".utf8)))
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let classifier = FundClassifier(folder: folder)
    var row = image().rows[0]
    row.name = "纳斯达克生物科技ETF"
    classifier.classify(&row, categories: Ledger().categories)
    XCTAssertEqual(row.category, "医疗")
    classifier.preferences.keywords["红利"] = "红利,高股息"
    row.name = "高股息精选A"
    classifier.classify(&row, categories: Ledger().categories + ["红利"])
    XCTAssertEqual(row.category, "红利")
    XCTAssertEqual(FundClassifier(folder: folder).preferences.keywords["红利"], "红利,高股息")
  }
  @MainActor func testLoanAttachmentBackupLegacyCompatibilityAndContacts() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let id = try XCTUnwrap(store.owner)
    let loan = Loan(owner: id, person: "张先生", direction: .lent, principal: 100000,
                    annualRate: 6, months: 12, method: .interestOnly, start: "2026-09-01", firstDue: "2026-10-01", note: "转账凭证")
    let bytes = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Wl6YQAAAABJRU5ErkJggg==")!
    let url = folder.appendingPathComponent("test.png")
    try bytes.write(to: url)
    try store.saveLoan(loan, attachments: [url, url])
    XCTAssertEqual(store.ledger.loans[0].attachmentSources?.count, 1)
    XCTAssertEqual(store.counterparties(owner: id), ["张先生"])
    XCTAssertEqual(store.counterparties(owner: UUID()), [])
    let backup = try LedgerBackup.capture(store.ledger, folder: folder)
    try backup.validate()
    XCTAssertEqual(backup.images.count, 1)
    let decoded = try JSONDecoder().decode(LedgerBackup.self, from: JSONEncoder().encode(backup))
    XCTAssertEqual(decoded.ledger.loans[0].attachmentSources, store.ledger.loans[0].attachmentSources)
    let legacy = try JSONDecoder().decode(Loan.self, from: JSONEncoder().encode(loan))
    XCTAssertNil(legacy.attachmentSources)
    // Optional-platform imports succeed and disabled screenshots are not opened.
    var selected = image()
    selected.url = url
    selected.parsed.document.hash = LedgerBackup.hash(bytes)
    var skipped = image()
    skipped.rows[0].enabled = false
    let result = try store.commitImport([selected, skipped], owner: id, date: "2026-09-30")
    XCTAssertEqual(result.added, 1)
    XCTAssertEqual(store.ledger.assets.first?.account, "未指定平台")
  }
}

extension WorkspaceTests {
  @MainActor func testInlineEditorFailuresKeepTheBookAndDatabaseUnchanged() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    try store.performUpdate { _ in } // Establish an on-disk baseline before testing rejected edits.
    let owner = try XCTUnwrap(store.owner)
    let originalName = store.scopeName
    XCTAssertThrowsError(try store.createBook(originalName))
    XCTAssertNil(store.error)
    XCTAssertEqual(store.owner, owner)
    XCTAssertThrowsError(try store.performUpdate { ledger in
      ledger.people.append(Person(name: "未保存的账本"))
      throw LedgerError.invalid("表单验证失败")
    })
    XCTAssertNil(store.error)
    XCTAssertEqual(store.people.count, 1)
    let reopened = LedgerStore(directory: folder)
    XCTAssertEqual(reopened.people.map(\.name), [originalName])
    XCTAssertEqual(reopened.owner, owner)
  }

  @MainActor func testDeletingPensionAccountRemovesItsHistoryAndKeepsOtherAccounts() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let owner = try XCTUnwrap(store.owner)
    let pension = Asset(owner: owner, account: "银行", name: "养老金", kind: .pension)
    let cash = Asset(owner: owner, account: "银行", name: "现金", kind: .cash)
    try store.performUpdate { ledger in
      ledger.assets = [pension, cash]
      ledger.putPension(PensionSnapshot(asset: pension.id, date: "2026-09-30", total: 10000,
        gain: 0, cash: 10000, holdings: []))
      ledger.pensionMovements = [PensionMovement(asset: pension.id, date: "2026-09-30", kind: .deposit, amount: 10000)]
      ledger.confirmations = [MonthConfirmation(asset: pension.id, month: "2026-09")]
      ledger.put(Valuation(asset: cash.id, date: "2026-09-30", value: 20000))
    }
    store.deleteAsset(pension.id)
    XCTAssertNil(store.error)
    let reopened = LedgerStore(directory: folder)
    XCTAssertEqual(reopened.assets.map(\.id), [cash.id])
    XCTAssertEqual(reopened.ledger.valuations.map(\.asset), [cash.id])
    XCTAssertTrue(reopened.ledger.pensionSnapshots?.isEmpty ?? false)
    XCTAssertTrue(reopened.ledger.pensionMovements?.isEmpty ?? false)
    XCTAssertTrue(reopened.ledger.confirmations.isEmpty)
    try LedgerBackup.capture(reopened.ledger, folder: folder).validate()
  }
}

extension WorkspaceTests {
  @MainActor func testLoanPagesHaveDisjointRecords() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let owner = try XCTUnwrap(store.owner)
    let lent = Loan(owner: owner, person: "借出对象", direction: .lent, principal: 10000, annualRate: 6, months: 12, method: .interestOnly, start: "2026-09-01", firstDue: "2026-10-01")
    let borrowed = Loan(owner: owner, person: "借入对象", direction: .borrowed, principal: 20000, annualRate: 6, months: 12, method: .interestOnly, start: "2026-09-01", firstDue: "2026-10-01")
    XCTAssertTrue(store.update { $0.loans = [lent, borrowed] })
    XCTAssertEqual(LoansView(store: store, onlyBorrowed: false).rows.map(\.id), [lent.id])
    XCTAssertEqual(LoansView(store: store, onlyBorrowed: true).rows.map(\.id), [borrowed.id])
  }
}

extension WorkspaceTests {
  @MainActor func testPensionImportMergesPagesAndReimportIsIdempotent() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let bytes = Data("pension parser fixture".utf8)
    let url = folder.appendingPathComponent("fixture.png")
    try bytes.write(to: url)
    var first = image()
    first.url = url; first.parsed.document.hash = LedgerBackup.hash(bytes)
    first.isPensionDetails = true; first.pensionTotal = "300"; first.pensionGain = "30"
    first.rows[0].name = "基金甲Y"
    var second = first
    second.id = UUID()
    var extra = first.rows[0]
    extra.id = UUID(); extra.name = "基金乙Y"; extra.amount = "200"; extra.gain = "20"
    second.rows.append(extra)
    let owner = try XCTUnwrap(store.owner)
    let result = try store.commitImport([first,second], owner: owner, date: "2026-09-30")
    XCTAssertEqual(result.added, 2)
    XCTAssertEqual(result.duplicates, 1)
    store.assetMonth = "2026-09"
    XCTAssertEqual(store.totals.pension, 30000)
    XCTAssertEqual(store.ledger.pensionSnapshots?.first?.holdings.count, 2)
    let repeated = try store.commitImport([first,second], owner: owner, date: "2026-09-30")
    XCTAssertEqual(repeated.added, 0)
    XCTAssertEqual(repeated.duplicates, 3)
  }
}

extension WorkspaceTests {
  @MainActor func testInstallmentNotesImagesAndReminderSurviveBackup() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LedgerStore(directory: folder)
    let owner = try XCTUnwrap(store.owner)
    let loan = Loan(owner: owner, person: "延期测试", direction: .lent, principal: 100000,
      annualRate: 6, months: 12, method: .interestOnly, start: "2026-08-01", firstDue: "2026-09-01")
    try store.saveLoan(loan, attachments: [])
    let bytes = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Wl6YQAAAABJRU5ErkJggg==")!
    let url = folder.appendingPathComponent("test.png"); try bytes.write(to: url)
    var receipt = LentReceipt(installment: 1, received: false, deferredDate: "2026-10-15", note: "约定改期", reminderAt: Day.date("2026-10-14"))
    try store.saveReceipt(loanID: loan.id, receipt: receipt, attachments: [url, url])
    let reopened = LedgerStore(directory: folder)
    let saved = try XCTUnwrap(reopened.loans.first?.receipts?.first)
    XCTAssertEqual(saved.note, "约定改期")
    XCTAssertEqual(saved.attachmentSources.count, 1)
    XCTAssertEqual(saved.reminderAt, receipt.reminderAt)
    let backup = try LedgerBackup.capture(reopened.ledger, folder: folder)
    try backup.validate()
    XCTAssertEqual(backup.images.count, 1)
    receipt = saved; receipt.received = true; receipt.receivedDate = "2026-10-01"; receipt.reminderAt = nil
    try reopened.saveReceipt(loanID: loan.id, receipt: receipt, attachments: [])
    XCTAssertEqual(reopened.loans[0].receipts?.count, 1)
    XCTAssertEqual(reopened.loans[0].receipts?[0].attachmentSources.count, 1)
    XCTAssertTrue(reopened.ledger.lentReminders(after: Day.date("2026-10-02")!).isEmpty)
  }
}
