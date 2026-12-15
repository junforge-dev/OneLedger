import Foundation
import LedgerCore

/// Editable exchange tables. Original images and specialized screenshot detail stay in the ledger.
/// Missing rows never mean deletion; stable IDs make repeated imports idempotent.
enum LedgerExcel {
  static let assetHeaders = ["账本", "账户", "资产名称", "类型", "代码", "分类", "估值日期", "总额（元）", "本金（元）", "收益（元）", "备注", "信用卡", "出账日", "还款日", "资产标识", "估值标识"]
  static let loanHeaders = ["账本", "往来对象", "方向", "原本金（元）", "还款方式", "年利率（%）", "期数", "起息日", "首期日期", "随借随还", "个人借入", "每月固定利息（元）", "约定总利息（元）", "分期手续费（元）", "手续费一次付清", "备注", "借贷标识", "前段只收息期数", "前段年利率（%）", "归档日期", "借款名称"]
  static let paymentHeaders = ["借贷标识", "往来对象", "日期", "期数", "本金（元）", "利息（元）", "记录标识"]
  struct Preview {
    let ledger: Ledger
    let added: Int
    let updated: Int
    let unchanged: Int
    var summary: String { "新增 \(added) 条 · 更新 \(updated) 条 · 未变 \(unchanged) 条" }
  }
  static func sheets(_ ledger: Ledger) -> [ExcelSheet] {
    let names = Dictionary(uniqueKeysWithValues: ledger.people.map { ($0.id,$0.name) })
    var assets = [assetHeaders]
    let grouped = Dictionary(grouping: ledger.valuations, by: \.asset)
    for a in ledger.assets {
      let valuations: [Valuation?] = (grouped[a.id] ?? []).sorted { $0.date < $1.date }.map { $0 }
      for v in valuations.isEmpty ? [nil] : valuations {
        assets.append([names[a.owner] ?? "", a.account, a.name, a.kind.rawValue, a.code, a.category,
          v?.date ?? "", v.map { Money.input($0.value) } ?? "", amount(v?.cost), amount(v?.gain), v?.userNote ?? "",
          a.creditCardAccount == nil ? "否" : "是", a.creditCardAccount?.statementDay.map(String.init) ?? "",
          a.creditCardAccount?.repaymentDay.map(String.init) ?? "", a.id.uuidString, v?.id.uuidString ?? ""])
      }
    }
    var loans = [loanHeaders], payments = [paymentHeaders]
    for l in ledger.loans {
      loans.append([names[l.owner] ?? "", l.person, l.direction.rawValue, Money.input(l.principal), l.method.rawValue,
        NSDecimalNumber(decimal: l.annualRate).stringValue, String(l.months), l.start, l.firstDue,
        l.isOnDemand ? "是" : "否", l.isPersonalBorrowing ? "是" : "否", amount(l.fixedMonthlyInterest), amount(l.agreedInterest),
        amount(l.creditCard?.totalFee), l.creditCard?.feeUpfront == true ? "是" : "否", l.note, l.id.uuidString, l.introductoryInterest.map { String($0.months) } ?? "",
        l.introductoryInterest.map { NSDecimalNumber(decimal: $0.annualRate).stringValue } ?? "", l.archivedOn ?? "", l.borrowingName ?? ""])
      for p in l.payments {
        payments.append([l.id.uuidString, l.person, p.date, String(p.installment), Money.input(p.principal), Money.input(p.interest), p.id.uuidString])
      }
    }
    return [ExcelSheet(name: "使用说明", rows: [
      ["OneLedger Excel", "填写说明"],
      ["范围", "全部账本的资产估值、借贷、已登记收付记录；包含已结清和已归档借贷。"],
      ["导入", "按原标识更新，未出现的记录保留；新增记录的标识留空。先预览，再合并。"],
      ["金额", "单位为元，最多两位小数；未知本金和收益留空，零请填 0。"],
      ["日期", "填写 YYYY-MM-DD，或 Excel 日期。只导出实际登记，沿用估值仅在总览中计算。"],
      ["月度资产", "每行一个账户在一个日期的估值；无估值的账户可留空日期和金额。"],
      ["新增借贷", "填账本、往来对象、方向、原本金、还款方式、年利率、期数、起息日和首期日期。"],
      ["先收息后分期", "填写前段只收息期数、前段年利率；还款方式及年利率为后段约定，期数为两段总期数。清空两项前段字段可恢复常规还款。"],
      ["随借随还", "填“是”或“否”；每月固定利息只适用于借出的先息后本、随借随还，年利率填 0。"],
      ["归档", "归档日期有值的借贷保留历史、不计入统计；清空归档日期可恢复。旧表缺少此列时保留原归档状态。"],
      ["已登记收付", "仅保存手工登记历史，不包含按日期自动计算的已收付；新增记录填写已有借贷标识。"],
      ["完整备份", "Excel 不含原图、养老金产品明细和分类设置；完整迁移请使用 .oneledger 备份。"],
      ["保留关联", "原图关联与历史记录保留；有截图合计或养老金产品的金额请在应用内修改。"],
      ["公式", "导入前请把公式粘贴为数值。不要修改表头和工作表名称。"]]),
      ExcelSheet(name: "月度资产", rows: assets, numericColumns: [7,8,9]),
      ExcelSheet(name: "借贷", rows: loans, numericColumns: [3,5,11,12,13,17,18]),
      ExcelSheet(name: "已登记收付", rows: payments, numericColumns: [4,5])]
  }
  static func preview(_ sheets: [ExcelSheet], merging current: Ledger) throws -> Preview {
    var next = current
    var added = 0, updated = 0, unchanged = 0
    func count<T: Equatable>(_ old: T?, _ new: T) {
      if let old { if old == new { unchanged += 1 } else { updated += 1 } } else { added += 1 }
    }
    func owner(_ name: String) throws -> UUID {
      let matches = next.people.filter { $0.name == name }
      guard matches.count <= 1 else { throw ExcelWorkbook.invalid("账本名称重复，请先在应用中区分账本：" + name) }
      if let person = matches.first { return person.id }
      let person = Person(name: name); next.people.append(person); added += 1; return person.id
    }
    let known = Set(["月度资产", "借贷", "已登记收付"])
    guard sheets.contains(where: { known.contains($0.name) }) else { throw ExcelWorkbook.invalid("请选择 OneLedger 导出的 Excel，按原表头填写后导入") }
    guard Set(sheets.map(\.name)).count == sheets.count else { throw ExcelWorkbook.invalid("存在重名工作表") }
    var seenAssets: [UUID:Asset] = [:], seenValuations = Set<String>(), seenLoans = Set<UUID>(), seenPayments = Set<UUID>()
    for row in try rows("月度资产", headers: assetHeaders, in: sheets) {
      do {
        let book = try owner(row.required("账本")), account = try row.required("账户"), name = try row.required("资产名称")
        guard let kind = AssetKind(rawValue: try row.required("类型")) else { throw ExcelWorkbook.invalid("类型须为基金、现金与存款、个人养老金、黄金、其他资产或其他负债") }
        let suppliedID = try row.uuid("资产标识")
        var asset = Asset(id: suppliedID ?? UUID(), owner: book, account: account, name: name, code: row["代码"], kind: kind, category: row["分类"].isEmpty ? "待分类" : row["分类"])
        let old = suppliedID.flatMap { id in next.assets.first { $0.id == id } } ?? (suppliedID == nil ? next.assets.first { $0.identity == asset.identity } : nil)
        asset.id = old?.id ?? asset.id
        if try row.flag("信用卡") {
          asset.creditCardAccount = CreditCardAccount(statementDay: try row.optionalInt("出账日"), repaymentDay: try row.optionalInt("还款日"))
        } else if !row["出账日"].isEmpty || !row["还款日"].isEmpty { throw ExcelWorkbook.invalid("填写出账日或还款日时，信用卡须填“是”") }
        if let previous = seenAssets[asset.id], previous != asset { throw ExcelWorkbook.invalid("同一账户的名称、分类或信用卡信息不一致") }
        if seenAssets[asset.id] == nil {
          count(old,asset); seenAssets[asset.id] = asset
          next.assets.removeAll { $0.id == asset.id }; next.assets.append(asset)
          if !next.categories.contains(asset.category) { next.categories.append(asset.category) }
        }
        if row["估值日期"].isEmpty {
          guard ["总额（元）","本金（元）","收益（元）","估值标识","备注"].allSatisfy({ row[$0].isEmpty }) else { throw ExcelWorkbook.invalid("填写金额或备注时，估值日期不能为空") }
          continue
        }
        let date = try row.date("估值日期"), suppliedValueID = try row.uuid("估值标识")
        let previous = suppliedValueID.flatMap { id in next.valuations.first { $0.id == id } } ?? (suppliedValueID == nil ? next.valuations.first { $0.asset == asset.id && $0.date == date } : nil)
        guard previous == nil || previous?.asset == asset.id else { throw ExcelWorkbook.invalid("估值标识不属于该资产") }
        let id = previous?.id ?? suppliedValueID ?? UUID()
        guard seenValuations.insert(asset.id.uuidString + date).inserted, seenValuations.insert(id.uuidString).inserted else { throw ExcelWorkbook.invalid("存在重复估值行") }
        var value = Valuation(id: id, asset: asset.id, date: date, value: try row.money("总额（元）"), cost: try row.optionalMoney("本金（元）"), gain: try row.optionalMoney("收益（元）"), pending: previous?.pending, source: previous?.source, note: row.values["备注"] ?? "")
        value.screenshotHoldings = previous?.screenshotHoldings
        if let previous {
          let amountsChanged = previous.date != value.date || previous.value != value.value || previous.cost != value.cost || previous.gain != value.gain
          let hasPension = (next.pensionSnapshots ?? []).contains { $0.asset == asset.id && $0.date == previous.date }
          guard !amountsChanged || (previous.screenshotHoldings == nil && !hasPension) else { throw ExcelWorkbook.invalid("该估值含截图合计或养老金产品明细，请在应用内修改金额和日期") }
          // Legacy system notes are not user notes; an unchanged workbook does not rewrite them.
          if (row.values["备注"] ?? "") == previous.userNote { value.note = previous.note }
        }
        count(previous,value); next.valuations.removeAll { $0.id == id }; next.valuations.append(value)
      } catch { throw row.context(error) }
    }
    for row in try rows("借贷", headers: Array(loanHeaders.prefix(17)), in: sheets) {
      do {
        let id = try row.uuid("借贷标识") ?? UUID()
        guard seenLoans.insert(id).inserted else { throw ExcelWorkbook.invalid("存在重复借贷标识") }
        let previous = next.loans.first { $0.id == id }
        guard let direction = LoanDirection(rawValue: try row.required("方向")), let method = RepaymentMethod(rawValue: try row.required("还款方式")) else { throw ExcelWorkbook.invalid("方向或还款方式无效") }
        var loan = Loan(id: id, owner: try owner(row.required("账本")), person: try row.required("往来对象"), direction: direction,
          principal: try row.money("原本金（元）"), annualRate: try row.decimal("年利率（%）"), months: try row.integer("期数"), method: method,
          start: try row.date("起息日"), firstDue: try row.date("首期日期"), note: row.values["备注"] ?? "", payments: previous?.payments ?? [])
        let phaseKeys = ["前段只收息期数", "前段年利率（%）"]
        let phaseColumns = phaseKeys.filter { row.values[$0] != nil }.count
        guard phaseColumns != 1 else { throw ExcelWorkbook.invalid("前段期数和利率表头须同时保留") }
        if phaseColumns == 0 {
          loan.introductoryInterest = previous?.introductoryInterest
        } else if phaseKeys.contains(where: { !row[$0].isEmpty }) {
          loan.introductoryInterest = IntroductoryInterest(months: try row.integer(phaseKeys[0]), annualRate: try row.decimal(phaseKeys[1]))
        }
        loan.archivedOn = row.values["归档日期"] == nil ? previous?.archivedOn
          : (row["归档日期"].isEmpty ? nil : try row.date("归档日期"))
        loan.borrowingName = row.values["借款名称"] == nil ? previous?.borrowingName
          : (row["借款名称"].isEmpty ? nil : row["借款名称"])
        loan.onDemand = try row.flag("随借随还") ? true : (previous?.onDemand == false ? false : nil)
        loan.personalBorrowing = try row.flag("个人借入") ? true : (previous?.personalBorrowing == false ? false : nil)
        loan.fixedMonthlyInterest = try row.optionalMoney("每月固定利息（元）")
        loan.agreedInterest = try row.optionalMoney("约定总利息（元）")
        if let fee = try row.optionalMoney("分期手续费（元）") { loan.creditCard = CreditCardInstallment(totalFee: fee, feeUpfront: try row.flag("手续费一次付清")) }
        loan.displayOrder = previous?.displayOrder; loan.attachmentSources = previous?.attachmentSources; loan.receipts = previous?.receipts
        count(previous,loan); next.loans.removeAll { $0.id == id }; next.loans.append(loan)
      } catch { throw row.context(error) }
    }
    for row in try rows("已登记收付", headers: paymentHeaders, in: sheets) {
      do {
        guard let loanID = try row.uuid("借贷标识"), let index = next.loans.firstIndex(where: { $0.id == loanID }) else { throw ExcelWorkbook.invalid("找不到对应借贷，请填写已有借贷标识") }
        if !row["往来对象"].isEmpty, row["往来对象"] != next.loans[index].person { throw ExcelWorkbook.invalid("往来对象与借贷标识不一致") }
        let suppliedID = try row.uuid("记录标识")
        var payment = Payment(installment: try row.integer("期数"), date: try row.date("日期"), principal: try row.money("本金（元）"), interest: try row.money("利息（元）"))
        let previous = suppliedID.flatMap { id in next.loans[index].payments.first { $0.id == id } }
        // Do not guess that two identical repayments are duplicates. IDs distinguish them.
        payment.id = suppliedID ?? UUID()
        guard seenPayments.insert(payment.id).inserted,
          !next.loans.enumerated().contains(where: { $0.offset != index && $0.element.payments.contains { $0.id == payment.id } }) else { throw ExcelWorkbook.invalid("收付记录标识重复或属于其他借贷") }
        count(previous,payment); next.loans[index].payments.removeAll { $0.id == payment.id }; next.loans[index].payments.append(payment)
      } catch { throw row.context(error) }
    }
    // Validate the whole prospective ledger before presenting or writing any change.
    try next.validate()
    return Preview(ledger: next, added: added, updated: updated, unchanged: unchanged)
  }
  static func fingerprint(_ ledger: Ledger) throws -> Data {
    let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]; return try encoder.encode(ledger)
  }
  private static func amount(_ value: Int64?) -> String { value.map(Money.input) ?? "" }
  private static func rows(_ name: String, headers: [String], in sheets: [ExcelSheet]) throws -> [Row] {
    guard let sheet = sheets.first(where: { $0.name == name }) else { return [] }
    guard let header = sheet.rows.first, Set(header).count == header.count, headers.allSatisfy(header.contains) else { throw ExcelWorkbook.invalid(name + "表头不完整或重复，请使用导出模板") }
    return sheet.rows.dropFirst().enumerated().compactMap { i, cells in
      guard cells.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return nil }
      return Row(sheet: name, number: i+2, values: Dictionary(uniqueKeysWithValues: header.enumerated().map { ($0.element, $0.offset < cells.count ? cells[$0.offset] : "") }))
    }
  }
  private struct Row {
    let sheet: String, number: Int, values: [String:String]
    subscript(_ key: String) -> String { values[key]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
    func required(_ key: String) throws -> String {
      guard !self[key].isEmpty else { throw ExcelWorkbook.invalid(key + "不能为空") }; return self[key]
    }
    func uuid(_ key: String) throws -> UUID? {
      if self[key].isEmpty { return nil }
      guard let id = UUID(uuidString: self[key]) else { throw ExcelWorkbook.invalid(key + "无效，新记录请留空") }; return id
    }
    func optionalMoney(_ key: String) throws -> Int64? { self[key].isEmpty ? nil : try money(key) }
    func money(_ key: String) throws -> Int64 {
      // Excel may save decimal cells in scientific notation; parse exactly, never via Double.
      let raw = try required(key)
      if let cents = Money.parse(raw) { return cents }
      let d = try decimal(key)
      var cents = d * 100, rounded = Decimal(); NSDecimalRound(&rounded, &cents, 0, .plain)
      guard rounded == cents, abs(cents) <= 100_000_000_000_000 else { throw ExcelWorkbook.invalid(key + "须为两位小数以内的金额") }
      return NSDecimalNumber(decimal: cents).int64Value
    }
    func decimal(_ key: String) throws -> Decimal {
      let raw = try required(key)
      guard raw.range(of: #"^[+-]?[0-9]+(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?$"#, options: .regularExpression) != nil,
        let value = Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX")), value.isFinite, abs(value) <= 1_000_000_000_000 else { throw ExcelWorkbook.invalid(key + "须为有效数字") }
      return value
    }
    func optionalInt(_ key: String) throws -> Int? { self[key].isEmpty ? nil : try integer(key) }
    func integer(_ key: String) throws -> Int {
      let d = try decimal(key), number = NSDecimalNumber(decimal: d)
      guard d >= -1_000_000, d <= 1_000_000, Decimal(number.intValue) == d else { throw ExcelWorkbook.invalid(key + "须为整数") }; return number.intValue
    }
    func flag(_ key: String) throws -> Bool {
      switch self[key] { case "是", "1", "TRUE": return true; case "", "否", "0", "FALSE": return false; default: throw ExcelWorkbook.invalid(key + "请填“是”或“否”") }
    }
    func date(_ key: String) throws -> String {
      let s = try required(key)
      if Day.date(s) != nil { return s }
      if let serial = Int(s), (61...2_958_465).contains(serial), let base = Day.date("1899-12-30"), let date = Day.calendar.date(byAdding: .day, value: serial, to: base) { return Day.string(date) }
      throw ExcelWorkbook.invalid(key + "请使用 YYYY-MM-DD 或 Excel 日期")
    }
    func context(_ error: Error) -> LedgerError { .invalid("\(sheet) · 第 \(number) 行：\(error.localizedDescription)") }
  }
}
