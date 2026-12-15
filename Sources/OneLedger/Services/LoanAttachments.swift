import AppKit
import LedgerCore

extension LedgerStore {
  func saveLoan(_ loan: Loan, attachments: [URL], editing: Bool = false) throws {
    var next = ledger
    var updated = loan
    if editing {
      guard let current = next.loans.first(where: { $0.id == loan.id }) else {
        throw LedgerError.invalid("这笔借贷记录已不存在")
      }
      updated = try current.revisingTerms(with: loan)
    }
    try updated.validate()
    var hashes = updated.attachmentSources ?? []
    let originals = folder.appendingPathComponent("Originals", isDirectory: true)
    try FileManager.default.createDirectory(at: originals, withIntermediateDirectories: true)
    for url in attachments {
      guard url.isFileURL else { throw LedgerError.invalid("请选择本机图片") }
      let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
      guard size <= 40_000_000 else { throw LedgerError.invalid("单张附件不能超过 40 MB") }
      let data = try Data(contentsOf: url)
      guard NSImage(data: data) != nil else { throw LedgerError.invalid("无法读取附件图片") }
      let hash = LedgerBackup.hash(data)
      if !hashes.contains(hash) { hashes.append(hash) }
      if !next.sources.contains(where: { $0.id == hash }) {
        let file = hash + "." + url.pathExtension.lowercased()
        try data.write(to: originals.appendingPathComponent(file), options: .atomic)
        next.sources.append(ImportSource(id: hash, file: file, rawText: "借贷备注附件"))
      }
    }
    updated.attachmentSources = hashes.isEmpty ? nil : hashes
    next.loans.removeAll { $0.id == loan.id }
    next.loans.append(updated)
    try performUpdate { $0 = next }
  }
  func counterparties(owner: UUID) -> [String] {
    Array(Set(ledger.loans.filter { $0.owner == owner }.map { $0.person.trimmingCharacters(in: .whitespacesAndNewlines) })).sorted()
  }
}

extension LedgerStore {
  func saveReceipt(loanID: UUID, receipt: LentReceipt, attachments: [URL]) throws {
    guard let index = ledger.loans.firstIndex(where: { $0.id == loanID }) else { throw LedgerError.invalid("借出记录不存在") }
    var current = ledger.loans[index]
    var entry = receipt
    var next = ledger
    let originals = folder.appendingPathComponent("Originals", isDirectory: true)
    try FileManager.default.createDirectory(at: originals, withIntermediateDirectories: true)
    for url in attachments {
      guard url.isFileURL else { throw LedgerError.invalid("请选择本机图片") }
      let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
      guard size <= 40_000_000 else { throw LedgerError.invalid("单张附件不能超过 40 MB") }
      let data = try Data(contentsOf: url)
      guard NSImage(data: data) != nil else { throw LedgerError.invalid("无法读取附件图片") }
      let hash = LedgerBackup.hash(data)
      if !entry.attachmentSources.contains(hash) { entry.attachmentSources.append(hash) }
      if !next.sources.contains(where: { $0.id == hash }) {
        let file = hash + "." + url.pathExtension.lowercased()
        try data.write(to: originals.appendingPathComponent(file), options: .atomic)
        next.sources.append(ImportSource(id: hash, file: file, rawText: "借出第 \(entry.installment) 期备注附件"))
      }
    }
    var entries = current.receipts ?? []
    entries.removeAll { $0.installment == entry.installment }
    entries.append(entry)
    current.receipts = entries
    next.loans[index] = current
    try performUpdate { $0 = next }
  }
}
