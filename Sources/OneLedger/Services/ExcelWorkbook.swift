import Foundation
import LedgerCore

/// Small, offline OOXML codec. Never extracts archives to the user's filesystem.
struct ExcelSheet: Equatable {
  var name: String
  var rows: [[String]]
  var numericColumns: Set<Int> = []
}

enum ExcelWorkbook {
  static func write(_ sheets: [ExcelSheet], to url: URL) throws {
    var files: [(String, Data)] = []
    func add(_ path: String, _ xml: String) { files.append((path, Data(xml.utf8))) }
    let ns = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    add("[Content_Types].xml", """
    <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>\(sheets.indices.map { "<Override PartName=\"/xl/worksheets/sheet\($0+1).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>" }.joined())</Types>
    """)
    add("_rels/.rels", "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>")
    add("xl/workbook.xml", "<workbook xmlns=\"\(ns)\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\"><sheets>" + sheets.enumerated().map { "<sheet name=\"\(escape($0.element.name))\" sheetId=\"\($0.offset+1)\" r:id=\"rId\($0.offset+1)\"/>" }.joined() + "</sheets></workbook>")
    add("xl/_rels/workbook.xml.rels", "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" + sheets.indices.map { "<Relationship Id=\"rId\($0+1)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet\($0+1).xml\"/>" }.joined() + "<Relationship Id=\"styles\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/></Relationships>")
    add("xl/styles.xml", """
    <styleSheet xmlns="\(ns)"><fonts count="2"><font><sz val="12"/><name val="Calibri"/></font><font><b/><sz val="12"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font></fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF2563EB"/><bgColor indexed="64"/></patternFill></fill></fills><borders count="1"><border/></borders><cellStyleXfs count="1"><xf/></cellStyleXfs><cellXfs count="3"><xf fontId="0" fillId="0" borderId="0" xfId="0"/><xf fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/><xf numFmtId="4" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>
    """)
    for (i, sheet) in sheets.enumerated() {
      let count = sheet.rows.map(\.count).max() ?? 1
      guard sheet.rows.count <= 100_000, count <= 64 else { throw invalid("工作表过大") }
      let cols = (0..<count).map { c in
        let header = sheet.rows.first?[safe: c] ?? ""
        let width = header.contains("标识") ? 38 : (header.contains("备注") || header.contains("名称") ? 30 : 22)
        return "<col min=\"\(c+1)\" max=\"\(c+1)\" width=\"\(width)\" customWidth=\"1\"/>"
      }.joined()
      var rows = ""
      for (r, row) in sheet.rows.enumerated() {
        rows += "<row r=\"\(r+1)\" ht=\"26\" customHeight=\"1\">"
        for (c, value) in row.enumerated() where !value.isEmpty {
          guard value.count <= 32767 else { throw invalid("\(sheet.name) 第 \(r+1) 行文字过长") }
          let ref = column(c) + String(r+1)
          if r > 0 && sheet.numericColumns.contains(c), value.range(of: #"^-?[0-9]+(?:\.[0-9]+)?$"#, options: .regularExpression) != nil {
            rows += "<c r=\"\(ref)\" s=\"2\"><v>\(value)</v></c>"
          } else {
            rows += "<c r=\"\(ref)\" t=\"inlineStr\" s=\"\(r == 0 ? 1 : 0)\"><is><t xml:space=\"preserve\">\(escape(value))</t></is></c>"
          }
        }
        rows += "</row>"
      }
      add("xl/worksheets/sheet\(i+1).xml", "<worksheet xmlns=\"\(ns)\"><sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews><cols>\(cols)</cols><sheetData>\(rows)</sheetData><autoFilter ref=\"A1:\(column(count-1))\(max(1,sheet.rows.count))\"/></worksheet>")
    }
    let data = archive(files)
    guard data.count <= 30_000_000 else { throw invalid("导出内容超过 30 MB，请使用完整备份") }
    try data.write(to: url, options: .atomic)
  }

  static func read(from url: URL) throws -> [ExcelSheet] {
    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
    guard size > 0, size <= 30_000_000 else { throw invalid("Excel 文件须小于 30 MB") }
    let entries = try directory(Data(contentsOf: url))
    func member(_ path: String) throws -> Data {
      guard let limit = entries[path], limit <= 40_000_000 else { throw invalid("缺少或过大的工作簿文件：" + path) }
      let task = Process(), pipe = Pipe()
      task.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
      task.arguments = ["-p", url.path, path]
      task.standardOutput = pipe; task.standardError = FileHandle.nullDevice
      try task.run()
      var data = Data()
      while let chunk = try pipe.fileHandleForReading.read(upToCount: 65536), !chunk.isEmpty {
        guard data.count + chunk.count <= limit else { task.terminate(); task.waitUntilExit(); throw invalid("解压内容超出声明大小") }
        data.append(chunk)
      }
      task.waitUntilExit()
      guard task.terminationStatus == 0, data.count == limit else { throw invalid("Excel 压缩内容损坏") }
      return data
    }
    let workbook = try XMLDocumentReader.parse(member("xl/workbook.xml"))
    guard !workbook.date1904 else { throw invalid("请将 Excel 日期系统设置为 1900 后重试") }
    let relations = try XMLDocumentReader.parse(member("xl/_rels/workbook.xml.rels"))
    let shared = entries["xl/sharedStrings.xml"] == nil ? [] : try XMLDocumentReader.parse(member("xl/sharedStrings.xml")).strings
    var sheets: [ExcelSheet] = []
    for (name, id) in workbook.sheets {
      guard let target = relations.relations[id] else { throw invalid("工作表关联无效") }
      let path = target.hasPrefix("/") ? String(target.dropFirst()) : "xl/" + target
      guard path.hasPrefix("xl/worksheets/"), !path.contains("..") else { throw invalid("工作表路径无效") }
      let parsed = try XMLDocumentReader.parse(member(path), shared: shared)
      sheets.append(ExcelSheet(name: name, rows: parsed.rows))
    }
    guard Set(sheets.map(\.name)).count == sheets.count else { throw invalid("工作表名称重复") }
    return sheets
  }
  static func invalid(_ message: String) -> LedgerError { .invalid(message) }
  private static func escape(_ s: String) -> String {
    String(s.unicodeScalars.filter { $0.value == 9 || $0.value == 10 || $0.value == 13 || $0.value >= 32 }).replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
  }
  private static func column(_ i: Int) -> String {
    var n = i + 1, result = ""
    while n > 0 { n -= 1; result = String(UnicodeScalar(65 + n % 26)!) + result; n /= 26 }
    return result
  }
  private static func archive(_ files: [(String, Data)]) -> Data {
    var data = Data(), central = Data()
    for (name, body) in files {
      let n = Data(name.utf8), crc = crc32(body), offset = data.count
      data.u32(0x04034b50); data.u16(20); data.u16(0x800); data.u16(0); data.u16(0); data.u16(0x21)
      data.u32(crc); data.u32(UInt32(body.count)); data.u32(UInt32(body.count)); data.u16(UInt16(n.count)); data.u16(0); data.append(n); data.append(body)
      central.u32(0x02014b50); central.u16(20); central.u16(20); central.u16(0x800); central.u16(0); central.u16(0); central.u16(0x21)
      central.u32(crc); central.u32(UInt32(body.count)); central.u32(UInt32(body.count)); central.u16(UInt16(n.count)); central.u16(0); central.u16(0); central.u16(0); central.u16(0); central.u32(0); central.u32(UInt32(offset)); central.append(n)
    }
    let offset = data.count; data.append(central)
    data.u32(0x06054b50); data.u16(0); data.u16(0); data.u16(UInt16(files.count)); data.u16(UInt16(files.count)); data.u32(UInt32(central.count)); data.u32(UInt32(offset)); data.u16(0)
    return data
  }
  private static let crcTable: [UInt32] = (0..<256).map { n in
    var c = UInt32(n); for _ in 0..<8 { c = c & 1 == 1 ? 0xedb88320 ^ (c >> 1) : c >> 1 }; return c
  }
  private static func crc32(_ data: Data) -> UInt32 {
    var crc: UInt32 = 0xffffffff
    for byte in data { crc = crcTable[Int((crc ^ UInt32(byte)) & 255)] ^ (crc >> 8) }
    return crc ^ 0xffffffff
  }
  private static func directory(_ d: Data) throws -> [String: Int] {
    guard d.count >= 22 else { throw invalid("不是有效的 .xlsx 文件") }
    let candidates = stride(from: d.count - 22, through: max(0, d.count - 65557), by: -1)
    guard let end = candidates.first(where: { d.word($0,4) == 0x06054b50 && $0 + 22 + d.word($0+20,2) == d.count }),
      d.word(end+4,2) == 0, d.word(end+6,2) == 0 else { throw invalid("不支持此 Excel 压缩格式") }
    let count = d.word(end+10,2), start = d.word(end+16,4), length = d.word(end+12,4)
    guard count > 0, count <= 500, start + length <= end else { throw invalid("Excel 文件结构异常") }
    var pos = start, total = 0, entries: [String:Int] = [:]
    for _ in 0..<count {
      guard pos + 46 <= end, d.word(pos,4) == 0x02014b50 else { throw invalid("Excel 文件目录损坏") }
      let size = d.word(pos+24,4), n = d.word(pos+28,2), extra = d.word(pos+30,2), comment = d.word(pos+32,2)
      guard pos+46+n+extra+comment <= end, d.word(pos+8,2) & 1 == 0, [0,8].contains(d.word(pos+10,2)) else { throw invalid("不支持加密的 Excel 文件") }
      guard let name = String(data: d.subdata(in: pos+46..<pos+46+n), encoding: .utf8), !name.contains(".."), !name.hasPrefix("/"), !name.contains("\\"), !name.contains("*"), !name.contains("?"), entries[name] == nil else { throw invalid("Excel 文件路径异常") }
      total += size
      guard size <= 40_000_000, total <= 100_000_000 else { throw invalid("Excel 解压后过大") }
      entries[name] = size; pos += 46+n+extra+comment
    }
    guard pos == start+length else { throw invalid("Excel 目录长度异常") }
    return entries
  }
}

private final class XMLDocumentReader: NSObject, XMLParserDelegate {
  var rows: [[String]] = [], strings: [String] = [], sheets: [(String,String)] = [], relations: [String:String] = [:]
  var date1904 = false
  private var shared: [String] = [], row: [String] = [], column = 0, kind = "", value = "", text = "", inValue = false, inText = false, inShared = false, cell = false, failure: Error?
  static func parse(_ data: Data, shared: [String] = []) throws -> XMLDocumentReader {
    guard let xml = String(data: data, encoding: .utf8), !xml.localizedCaseInsensitiveContains("<!DOCTYPE"), !xml.localizedCaseInsensitiveContains("<!ENTITY") else { throw ExcelWorkbook.invalid("不支持此 Excel XML 内容") }
    let result = XMLDocumentReader(); result.shared = shared
    let parser = XMLParser(data: data); parser.delegate = result; parser.shouldResolveExternalEntities = false
    guard parser.parse(), result.failure == nil else { throw result.failure ?? ExcelWorkbook.invalid("Excel XML 内容损坏") }
    return result
  }
  func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String:String]) {
    switch name {
    case "workbookPr": date1904 = a["date1904"] == "1" || a["date1904"] == "true"
    case "sheet": if let name = a["name"], let id = a["r:id"] { sheets.append((name,id)) }
    case "Relationship": if a["TargetMode"] != "External", let id = a["Id"], let target = a["Target"] { relations[id] = target }
    case "row": row = []
    case "c":
      cell = true; value = ""; text = ""; kind = a["t"] ?? ""
      let letters = (a["r"] ?? "").prefix { $0.isASCII && $0.isLetter }
      guard !letters.isEmpty, letters.count <= 3 else { fail(parser,"单元格位置无效"); return }
      column = letters.uppercased().utf8.reduce(0) { $0*26 + Int($1)-64 } - 1
      if !(0..<64).contains(column) { fail(parser,"Excel 最多支持 64 列") }
    case "v": inValue = true
    case "t": inText = true
    case "si": inShared = true; text = ""
    case "f": fail(parser,"请先把公式粘贴为数值，再导入 Excel")
    default: break
    }
  }
  func parser(_ parser: XMLParser, foundCharacters string: String) {
    if inValue { value += string }; if inText && (cell || inShared) { text += string }
    if value.count > 32767 || text.count > 32767 { fail(parser,"单元格文字过长") }
  }
  func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
    switch name {
    case "v": inValue = false
    case "t": inText = false
    case "si": strings.append(text); inShared = false
    case "c":
      var result = kind == "inlineStr" ? text : value
      if kind == "s" {
        guard let index = Int(value), shared.indices.contains(index) else { fail(parser,"共享文字索引无效"); return }
        result = shared[index]
      }
      if kind == "e" { fail(parser,"Excel 中含有错误单元格"); return }
      guard (0..<64).contains(column) else { return }
      while row.count <= column { row.append("") }; row[column] = result; cell = false
    case "row": rows.append(row); if rows.count > 100_000 { fail(parser,"Excel 最多支持 100000 行") }
    default: break
    }
  }
  private func fail(_ parser: XMLParser, _ message: String) { failure = ExcelWorkbook.invalid(message); parser.abortParsing() }
}
private extension Data {
  mutating func u16(_ v: UInt16) { append(UInt8(v & 255)); append(UInt8(v >> 8)) }
  mutating func u32(_ v: UInt32) { u16(UInt16(v & 65535)); u16(UInt16(v >> 16)) }
  func word(_ p: Int, _ n: Int) -> Int { (0..<n).reduce(0) { $0 | (Int(self[p+$1]) << ($1*8)) } }
}
private extension Array {
  subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
