import Foundation
import LedgerCore

do {
  var paths = Array(CommandLine.arguments.dropFirst())
  guard !paths.isEmpty else { throw LedgerError.invalid("Usage: LedgerAudit image.png [...] ") }
  let encoder = JSONEncoder()
  encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
  if paths.first == "--verify-backup" {
    guard paths.count == 2 else { throw LedgerError.invalid("Usage: LedgerAudit --verify-backup file.oneledger") }
    let backup = try LedgerBackup.read(from: URL(fileURLWithPath: paths[1]))
    print("Valid backup: \(backup.ledger.people.count) books, \(backup.ledger.assets.count) assets, \(backup.ledger.loans.count) loans, \(backup.images.count) images")
  } else if paths.first == "--verify-import" {
    paths.removeFirst()
    var ledger = Ledger()
    var records: [ImportRecord] = []
    var rawRows = 0
    for path in paths {
      let url = URL(fileURLWithPath: path)
      let parsed = try JSONDecoder().decode(ParsedScreenshot.self, from: Data(contentsOf: url))
      let account =
        parsed.document.text.contains("账户总览")
        ? "Bank test account" : parsed.platform == "京东金融" ? "JD test account" : "Blue test account"
      for row in parsed.rows {
        let a = Asset(
          owner: ledger.people[0].id, account: account, name: row.name, kind: row.kind,
          category: row.category)
        records.append(
          ImportRecord(
            asset: a,
            valuation: Valuation(
              asset: a.id, date: "2000-01-01", value: row.value, cost: row.costCandidate,
              gain: row.gain, pending: row.pending)))
      }
      rawRows += parsed.rows.count
    }
    let r = try ledger.applyImport(records)
    let again = try ledger.applyImport(records)
    let temp = FileManager.default.temporaryDirectory.appendingPathComponent(
      "OneLedgerAudit-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: temp) }
    let db = try Database(url: temp.appendingPathComponent("ledger.sqlite"))
    try db.save(ledger)
    let loaded = try db.load()
    let totals = loaded.totals(on: "2000-01-01")
    let result: [String: Int64] = [
      "rawRows": Int64(rawRows), "added": Int64(r.added), "duplicates": Int64(r.duplicates),
      "reimportAdded": Int64(again.added), "reimportDuplicates": Int64(again.duplicates),
      "fundCount": Int64(loaded.assets.filter { $0.kind == .fund }.count), "assets": totals.assets,
      "funds": totals.funds, "cash": totals.cash, "pension": totals.pension, "other": totals.other,
    ]
    print(String(data: try encoder.encode(result), encoding: .utf8)!)
  } else {
    for path in paths {
      let doc = try ScreenshotOCR.recognize(URL(fileURLWithPath: path))
      print(String(data: try encoder.encode(ScreenshotParser.parse(doc)), encoding: .utf8)!)
    }
  }
} catch {
  fputs("\(error)\n", stderr)
  exit(1)
}
