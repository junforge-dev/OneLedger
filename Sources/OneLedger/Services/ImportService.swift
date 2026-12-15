import Foundation
import LedgerCore

extension LedgerStore {
  func prepareImport(_ images: [ReviewImage], owner: UUID, date: String) throws -> ImportPlan {
    if let problem = images.flatMap(\.problems).first {
      let filename = images.first { $0.id == problem.image }?.url.lastPathComponent ?? "截图"
      throw LedgerError.invalid("\(filename)：\(problem.message)")
    }
    guard images.contains(where: { $0.rows.contains(where: \.enabled) }) else {
      throw LedgerError.invalid("请至少选择一项入账")
    }
    guard people.contains(where: { $0.id == owner }), Day.date(date) != nil, date <= Day.today else {
      throw LedgerError.invalid("请选择有效的账本与估值日期")
    }
    var next = ledger
    for image in ledger.screenshots(owner: owner, month: String(date.prefix(7))) {
      next.registerScreenshot(image)
    }
    var records: [ImportRecord] = []
    var originals: [ImportOriginal] = []
    for image in images where image.rows.contains(where: \.enabled) {
      let platform = image.account.trimmingCharacters(in: .whitespacesAndNewlines)
      let account = platform.isEmpty ? "未指定平台" : platform
      for row in image.rows where row.enabled && !image.isPensionDetails {
        guard !row.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          let value = Money.parse(row.amount), value >= 0
        else { throw LedgerError.invalid("请核对名称与金额") }
        let gain = row.gain.isEmpty ? nil : Money.parse(row.gain)
        let cost = row.useCost ? Money.parse(row.cost) : nil
        guard row.gain.isEmpty || gain != nil, !row.useCost || (cost != nil && cost! >= 0) else {
          throw LedgerError.invalid("收益或本金格式错误")
        }
        let a = Asset(
          owner: owner, account: account, name: row.name, code: row.code, kind: row.kind,
          category: row.category)
        records.append(
          ImportRecord(
            asset: a,
            valuation: Valuation(
              asset: a.id, date: date, value: value, cost: cost, gain: gain, pending: row.pending,
              source: image.parsed.document.hash)))
      }
      let hash = image.parsed.document.hash
      if let existing = next.sources.first(where: { $0.id == hash }) {
        originals.append(ImportOriginal(url: image.url, hash: hash, filename: existing.file))
      } else {
        let filename = hash + "." + image.url.pathExtension.lowercased()
        originals.append(ImportOriginal(url: image.url, hash: hash, filename: filename))
        next.sources.append(
          ImportSource(id: hash, file: filename, rawText: image.parsed.document.text))
      }
    }
    let ordinary = try next.applyImport(records.filter { $0.asset.kind != .fund }, replacingMonth: true)
    let funds = try next.applyFundScreenshots(records.filter { $0.asset.kind == .fund })
    let result = (added: ordinary.added + funds.added, duplicates: ordinary.duplicates + funds.duplicates)
    var pensionAdded = 0
    var pensionRows = 0
    var pensionPages: [UUID: PensionSnapshot] = [:]
    for image in images where image.isPensionDetails && image.rows.contains(where: \.enabled) {
      let available = next.assets.filter { $0.owner == owner && $0.kind == .pension }
      let matching = image.pensionAsset.flatMap { id in available.first { $0.id == id } }
      if matching == nil && available.count > 1 { throw LedgerError.invalid("请选择这张养老金截图对应的账户") }
      let asset = matching ?? available.first ?? Asset(owner: owner, account: image.account.isEmpty ? "养老金账户" : image.account, name: "个人养老金", kind: .pension)
      if !next.assets.contains(where: { $0.id == asset.id }) { next.assets.append(asset) }
      let holdings = image.rows.filter(\.enabled).map { PensionHolding(name: $0.name, value: Money.parse($0.amount)!, gain: $0.gain.isEmpty ? nil : Money.parse($0.gain)) }
      var snapshot = PensionSnapshot(asset: asset.id, date: date, total: Money.parse(image.pensionTotal)!, gain: image.pensionGain.isEmpty ? nil : Money.parse(image.pensionGain), cash: Money.parse(image.pensionCash)!, holdings: holdings, source: image.parsed.document.hash)
      if let previous = pensionPages[asset.id] { snapshot = try previous.merging(snapshot) }
      pensionPages[asset.id] = snapshot
      pensionRows += holdings.count
    }
    for snapshot in pensionPages.values {
      if let old = (next.pensionSnapshots ?? []).first(where: { $0.asset == snapshot.asset && $0.date == date }),
        old.total == snapshot.total && old.gain == snapshot.gain && old.cash == snapshot.cash && old.imageSources == snapshot.imageSources && old.holdings.map({ "\($0.name)|\($0.value)|\($0.gain ?? 0)" }) == snapshot.holdings.map({ "\($0.name)|\($0.value)|\($0.gain ?? 0)" }) {
        continue
      } else {
        let month = String(date.prefix(7))
        let userNote = next.valuation(snapshot.asset, in: month)?.userNote ?? ""
        next.pensionSnapshots?.removeAll { $0.asset == snapshot.asset && $0.date.hasPrefix(month + "-") }
        next.valuations.removeAll { $0.asset == snapshot.asset && $0.date.hasPrefix(month + "-") }
        next.confirmations.removeAll { $0.asset == snapshot.asset && $0.month == month }
        next.putPension(snapshot, note: userNote)
        pensionAdded += snapshot.holdings.count
      }
    }
    for image in images where image.rows.contains(where: \.enabled) {
      var record = AssetScreenshot(owner: owner, date: date, source: image.parsed.document.hash,
        account: image.account, note: image.note.trimmingCharacters(in: .whitespacesAndNewlines))
      if let old = next.screenshots(owner: owner, month: record.month).first(where: { $0.id == record.id }),
        record.note.isEmpty { record.note = old.note }
      next.registerScreenshot(record)
      if !image.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
        let index = next.assetScreenshots?.firstIndex(where: { $0.id == record.id }) {
        next.assetScreenshots?[index].note = record.note
      }
    }
    try next.validate()
    let submittedSources = Set(records.compactMap { $0.valuation.source })
    let equalAmounts = next.assets.filter { $0.owner == owner && $0.kind == .fund }.flatMap { asset in
      (next.valuation(asset.id, in: String(date.prefix(7)))?.fundScreenshotHoldings ?? []).map { (asset, $0) }
    }
    var reminders: [String] = []
    for (asset, holding) in equalAmounts where submittedSources.contains(holding.source) {
      if equalAmounts.contains(where: { other, value in
        let sameFund = !asset.code.isEmpty && !other.code.isEmpty ? asset.code == other.code :
          Asset.normalized(asset.name) == Asset.normalized(other.name)
        return value.source != holding.source && value.value == holding.value && sameFund
      }) {
        let reminder = "\(asset.name)：不同截图的持有金额完全一致（\(Money.format(holding.value))），可能重复上传，请核对。"
        if !reminders.contains(reminder) { reminders.append(reminder) }
      }
    }
    return ImportPlan(ledger: next, originals: originals, added: result.added + pensionAdded,
      duplicates: result.duplicates + pensionRows - pensionAdded, reminders: reminders)
  }
}

struct ImportOriginal {
  var url: URL
  var hash: String
  var filename: String
}
struct ImportPlan {
  var ledger: Ledger
  var originals: [ImportOriginal]
  var added: Int
  var duplicates: Int
  var reminders: [String] = []
}

extension LedgerStore {
  /// Validate and stage the whole ledger first. Only then write originals and commit;
  /// newly created files are rolled back if writing or database persistence fails.
  func commitImport(_ images: [ReviewImage], owner: UUID, date: String) throws -> (added: Int, duplicates: Int) {
    let plan = try prepareImport(images, owner: owner, date: date)
    let originals = folder.appendingPathComponent("Originals", isDirectory: true)
    try FileManager.default.createDirectory(at: originals, withIntermediateDirectories: true)
    var created: [URL] = []
    do {
      for original in plan.originals {
        let data = try Data(contentsOf: original.url)
        guard LedgerBackup.hash(data) == original.hash else {
          throw LedgerError.invalid("原图在识别后发生变化，请重新导入")
        }
        let destination = originals.appendingPathComponent(original.filename)
        if !FileManager.default.fileExists(atPath: destination.path) {
          try data.write(to: destination, options: .atomic)
          created.append(destination)
        } else if LedgerBackup.hash(try Data(contentsOf: destination)) != original.hash {
          throw LedgerError.invalid("已保存的原图不完整，请检查备份")
        }
      }
      try performUpdate { $0 = plan.ledger }
    } catch {
      for url in created { try? FileManager.default.removeItem(at: url) }
      throw error
    }
    return (plan.added, plan.duplicates)
  }
}
