import XCTest
import LedgerCore
@testable import OneLedger

final class ExcelTests: XCTestCase {
  private func fixture() -> Ledger {
    var l = Ledger()
    let a = Asset(owner: l.people[0].id, account: "支付宝", name: "基金 & <A>", code: "001234", kind: .fund)
    l.assets = [a]
    l.valuations = [Valuation(asset: a.id, date: "2026-10-01", value: 123456789, cost: 100000000, gain: 23456789, note: "=不是公式\n第二行")]
    var loan = Loan(owner: l.people[0].id, person: "测试联系人", direction: .lent, principal: 1000000, annualRate: 0, months: 12, method: .interestOnly, start: "2026-01-01", firstDue: "2026-02-01")
    loan.onDemand = true; loan.fixedMonthlyInterest = 10000; loan.displayOrder = 2
    loan.payments = [Payment(installment: 0, date: "2026-03-01", principal: 100000, interest: 0)]
    l.loans = [loan]
    return l
  }
  private func temporary() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".xlsx") }

  func testCompressedSharedStringsSparseCellsAndRichText() throws {
    let folder = Bundle.module.resourceURL!.appendingPathComponent("Fixtures")
    let sheets = try ExcelWorkbook.read(from: folder.appendingPathComponent("shared-strings.xlsx"))
    XCTAssertEqual(sheets[0].rows, [["名称"], ["测试联系人", "", "1.25E4"]])
  }
  func testFormulaAndExternalEntityContentAreRejected() throws {
    let folder = Bundle.module.resourceURL!.appendingPathComponent("Fixtures")
    for name in ["formula", "entity"] {
      XCTAssertThrowsError(try ExcelWorkbook.read(from: folder.appendingPathComponent(name + ".xlsx")))
    }
  }

  func testXLSXRoundTripPreservesDatesCodesMoneyNotesAndLoanHistory() throws {
    let original = fixture(), url = temporary()
    defer { try? FileManager.default.removeItem(at: url) }
    try ExcelWorkbook.write(LedgerExcel.sheets(original), to: url)
    let sheets = try ExcelWorkbook.read(from: url)
    XCTAssertEqual(sheets[1].rows[1][4], "001234")
    XCTAssertEqual(sheets[1].rows[1][7], "1234567.89")
    let preview = try LedgerExcel.preview(sheets, merging: original)
    XCTAssertEqual(preview.added, 0); XCTAssertEqual(preview.updated, 0)
    XCTAssertEqual(preview.ledger.assets, original.assets)
    XCTAssertEqual(preview.ledger.valuations, original.valuations)
    XCTAssertEqual(preview.ledger.loans, original.loans)
  }
  func testAssetUpdateAndNewMonthDoNotDeleteOtherMonths() throws {
    let original = fixture()
    var sheets = LedgerExcel.sheets(original)
    sheets[1].rows[1][7] = "1234567.90"
    var new = sheets[1].rows[1]; new[6] = "2026-11-01"; new[7] = "2000000"; new[15] = ""
    sheets[1].rows.append(new)
    let result = try LedgerExcel.preview(sheets, merging: original)
    XCTAssertEqual(result.added, 1); XCTAssertEqual(result.updated, 1)
    XCTAssertEqual(result.ledger.valuations.count, 2)
    XCTAssertNil(result.ledger.valuation(original.assets[0].id, in: "2026-12"))
    XCTAssertEqual(result.ledger.loans, original.loans)
  }
  func testFreshLedgerImportAndRepeatImportUseStableIDs() throws {
    let original = fixture(), sheets = LedgerExcel.sheets(original)
    var empty = Ledger(); empty.people = original.people
    let first = try LedgerExcel.preview(sheets, merging: empty)
    XCTAssertEqual(first.ledger.loans[0].payments, original.loans[0].payments)
    XCTAssertEqual(first.ledger.assets, original.assets)
    let repeated = try LedgerExcel.preview(sheets, merging: first.ledger)
    XCTAssertEqual(repeated.added + repeated.updated, 0)
  }
  func testInvalidRowsAreAtomicAndIncludeLocation() throws {
    let original = fixture(), before = try LedgerExcel.fingerprint(original)
    var sheets = LedgerExcel.sheets(original)
    sheets[1].rows[1][7] = "123.456"
    XCTAssertThrowsError(try LedgerExcel.preview(sheets, merging: original)) { error in
      XCTAssertTrue(error.localizedDescription.contains("月度资产 · 第 2 行"))
    }
    XCTAssertEqual(try LedgerExcel.fingerprint(original), before)
    sheets = LedgerExcel.sheets(original); sheets[2].rows[1][7] = "2026-02-30"
    XCTAssertThrowsError(try LedgerExcel.preview(sheets, merging: original))
    sheets = LedgerExcel.sheets(original); sheets[1].rows.append(sheets[1].rows[1])
    XCTAssertThrowsError(try LedgerExcel.preview(sheets, merging: original))
  }
  func testExcelSerialDateAndScientificNumericValues() throws {
    let original = fixture()
    var sheets = LedgerExcel.sheets(original)
    sheets[1].rows[1][6] = "46296" // 2026-10-01
    sheets[1].rows[1][7] = "1.23456789E6"
    let result = try LedgerExcel.preview(sheets, merging: original)
    XCTAssertEqual(result.ledger.valuations[0].date, "2026-10-01")
    XCTAssertEqual(result.ledger.valuations[0].value, original.valuations[0].value)
  }
  func testCorruptAndNonExcelArchivesFailWithoutWriting() throws {
    let url = temporary(); defer { try? FileManager.default.removeItem(at: url) }
    try Data("not a zip file".utf8).write(to: url)
    XCTAssertThrowsError(try ExcelWorkbook.read(from: url))
    try ExcelWorkbook.write([ExcelSheet(name: "陌生表格", rows: [["姓名","金额"],["甲","1"]])], to: url)
    XCTAssertThrowsError(try LedgerExcel.preview(ExcelWorkbook.read(from: url), merging: fixture()))
  }
  func testProtectedPensionAmountsCannotInvalidateProductDetail() throws {
    var original = fixture()
    let pension = Asset(owner: original.people[0].id, account: "招行", name: "养老金", kind: .pension)
    original.assets.append(pension)
    original.putPension(PensionSnapshot(asset: pension.id, date: "2026-10-01", total: 100000, gain: 5000, cash: 20000, holdings: [PensionHolding(name: "产品", value: 80000, gain: 5000)]))
    var sheets = LedgerExcel.sheets(original)
    let index = try XCTUnwrap(sheets[1].rows.firstIndex { $0.last == original.valuations.last?.id.uuidString })
    let unchanged = try LedgerExcel.preview(sheets, merging: original)
    XCTAssertEqual(unchanged.ledger.pensionSnapshots, original.pensionSnapshots)
    sheets[1].rows[index][7] = "2000"
    XCTAssertThrowsError(try LedgerExcel.preview(sheets, merging: original))
  }
  func testEmptyIDAccountMatchesIdentityAndUnknownAmountStaysNil() throws {
    let original = fixture()
    var sheets = LedgerExcel.sheets(original)
    sheets[1].rows[1][14] = ""; sheets[1].rows[1][15] = ""
    sheets[1].rows[1][8] = ""; sheets[1].rows[1][9] = ""
    let result = try LedgerExcel.preview(sheets, merging: original)
    XCTAssertEqual(result.ledger.assets.count, 1)
    XCTAssertNil(result.ledger.valuations[0].cost)
    XCTAssertNil(result.ledger.valuations[0].gain)
  }
}

extension ExcelTests {
  func testStagedLoanWorkbookRoundTripAndLegacySheetPreservePhases() throws {
    var ledger = Ledger()
    var loan = Loan(owner: ledger.people[0].id, person: "分段联系人", direction: .lent, principal: 120_000,
      annualRate: 24, months: 5, method: .annuity, start: "2026-01-01", firstDue: "2026-02-01")
    loan.introductoryInterest = IntroductoryInterest(months: 2, annualRate: 12)
    ledger.loans = [loan]
    let url = temporary(); defer { try? FileManager.default.removeItem(at: url) }
    try ExcelWorkbook.write(LedgerExcel.sheets(ledger), to: url)
    let sheets = try ExcelWorkbook.read(from: url)
    var empty = Ledger(); empty.people = ledger.people
    let imported = try LedgerExcel.preview(sheets, merging: empty).ledger.loans[0]
    XCTAssertEqual(imported.introductoryInterest, loan.introductoryInterest)
    XCTAssertEqual(imported.schedule, loan.schedule)
    var legacy = sheets
    legacy[2].rows = legacy[2].rows.map { Array($0.prefix(17)) }
    let retained = try LedgerExcel.preview(legacy, merging: ledger).ledger.loans[0]
    XCTAssertEqual(retained.introductoryInterest, loan.introductoryInterest)
  }
  func testArchivedLoansSurviveExcelAndLegacyImportsAndStayOutOfPersonTotals() throws {
    var original = fixture()
    original.loans[0].archivedOn = "2026-10-12"
    let url = temporary()
    defer { try? FileManager.default.removeItem(at: url) }
    try ExcelWorkbook.write(LedgerExcel.sheets(original), to: url)
    let sheets = try ExcelWorkbook.read(from: url)
    var empty = Ledger(); empty.people = original.people
    let imported = try LedgerExcel.preview(sheets, merging: empty).ledger
    XCTAssertEqual(imported.loans[0].archivedOn, "2026-10-12")
    XCTAssertEqual(imported.loans[0].payments, original.loans[0].payments)
    var legacy = sheets
    legacy[2].rows = legacy[2].rows.map { Array($0.prefix(17)) }
    XCTAssertEqual(try LedgerExcel.preview(legacy, merging: original).ledger.loans[0].archivedOn, "2026-10-12")
    let totals = LoanPersonTotals(snapshots: [LoanSnapshot(loan: imported.loans[0], on: "2026-11-12")])
    XCTAssertEqual(totals.remainingPrincipal, 0)
    XCTAssertEqual(totals.earnedInterest, 0)
    XCTAssertEqual(totals.paidTotal, 0)
    XCTAssertEqual(totals.scheduledMonth.total, 0)
    var restored = sheets
    restored[2].rows[1][19] = ""
    XCTAssertNil(try LedgerExcel.preview(restored, merging: original).ledger.loans[0].archivedOn)
  }

}

extension ExcelTests {
  func testBorrowingNameRoundTripAndOldWorkbookPreserveName() throws {
    var ledger = fixture()
    ledger.loans[0].borrowingName = "闪电贷"
    var sheets = LedgerExcel.sheets(ledger)
    let column = try XCTUnwrap(sheets[2].rows[0].firstIndex(of: "借款名称"))
    XCTAssertEqual(sheets[2].rows[1][column], "闪电贷")
    XCTAssertEqual(try LedgerExcel.preview(sheets, merging: ledger).ledger.loans[0].borrowingName, "闪电贷")
    sheets[2].rows[1][column] = ""
    XCTAssertNil(try LedgerExcel.preview(sheets, merging: ledger).ledger.loans[0].borrowingName)
    for index in sheets[2].rows.indices { sheets[2].rows[index].remove(at: column) }
    XCTAssertEqual(try LedgerExcel.preview(sheets, merging: ledger).ledger.loans[0].borrowingName, "闪电贷")
  }
}
