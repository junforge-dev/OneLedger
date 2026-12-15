import AppKit
import LedgerCore
import SwiftUI
import UniformTypeIdentifiers

struct ExcelSettingsView: View {
  let store: LedgerStore
  @State private var busy = false
  @State private var message = ""
  @State private var failure = false
  @State private var preview: LedgerExcel.Preview?
  @State private var baseline: Data?
  @State private var confirm = false
  @State private var safety: URL?

  var body: some View {
    Panel("Excel") {
      Text("导出全部账本的资产与借贷，编辑后可重新导入。")
        .font(.callout).foregroundStyle(.secondary)
      HStack {
        Button("导出 Excel", systemImage: "square.and.arrow.up") { export() }
          .buttonStyle(LedgerButtonStyle(prominent: true))
        Button("导入 Excel", systemImage: "square.and.arrow.down") { chooseFile() }
          .buttonStyle(LedgerButtonStyle())
      }.disabled(busy || !store.ready)
      if let safety {
        Button("查看导入前备份", systemImage: "folder") {
          NSWorkspace.shared.activateFileViewerSelecting([safety])
        }.buttonStyle(LedgerButtonStyle())
      }
      if busy { ProgressView("正在处理…").controlSize(.small) }
      if !message.isEmpty {
        Label(message, systemImage: failure ? "exclamationmark.circle" : "checkmark.circle")
          .font(.callout).foregroundStyle(failure ? Color.orange : .teal).textSelection(.enabled)
      }
    }
    .confirmationDialog("合并 Excel 数据？", isPresented: $confirm, titleVisibility: .visible) {
      Button("备份并导入") { apply() }
      Button("取消", role: .cancel) { preview = nil; baseline = nil }
    } message: {
      Text((preview?.summary ?? "") + "\n相同标识更新，其他记录保留。导入前自动备份。")
    }
  }
  private func export() {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [UTType(filenameExtension: "xlsx")!]
    panel.nameFieldStringValue = "OneLedger-\(Day.today).xlsx"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    let ledger = store.ledger
    busy = true; message = ""
    Task { @MainActor in
      defer { busy = false }
      do {
        try await Task.detached { try ExcelWorkbook.write(LedgerExcel.sheets(ledger), to: url) }.value
        failure = false; message = "已导出：" + url.lastPathComponent
      } catch { failure = true; message = error.localizedDescription }
    }
  }
  private func chooseFile() {
    let panel = NSOpenPanel(); panel.allowedContentTypes = [UTType(filenameExtension: "xlsx")!]
    panel.allowsMultipleSelection = false; panel.canChooseDirectories = false
    guard panel.runModal() == .OK, let url = panel.url else { return }
    let ledger = store.ledger
    busy = true; message = ""; preview = nil
    Task { @MainActor in
      defer { busy = false }
      do {
        let result = try await Task.detached {
          let sheets = try ExcelWorkbook.read(from: url)
          return (try LedgerExcel.preview(sheets, merging: ledger), try LedgerExcel.fingerprint(ledger))
        }.value
        preview = result.0; baseline = result.1
        failure = false
        if result.0.added + result.0.updated == 0 { message = "数据一致，无需导入。" }
        else { confirm = true }
      } catch { failure = true; message = error.localizedDescription }
    }
  }
  private func apply() {
    guard let preview, let baseline else { return }
    let current = store.ledger, folder = store.folder
    busy = true; message = ""
    Task { @MainActor in
      defer { busy = false; self.preview = nil; self.baseline = nil }
      do {
        guard try LedgerExcel.fingerprint(current) == baseline else { throw LedgerError.invalid("账本已变化，请重新选择 Excel 文件") }
        let backupURL = folder.appendingPathComponent("BeforeExcel-\(Day.today)-\(UUID().uuidString).oneledger")
        try await Task.detached { try LedgerBackup.capture(current, folder: folder).write(to: backupURL) }.value
        guard try store.matchesSavedLedger(baseline) else { throw LedgerError.invalid("账本已变化，请重新选择 Excel 文件") }
        try store.performUpdate { $0 = preview.ledger }
        safety = backupURL
        failure = false; message = "导入完成：" + preview.summary
      } catch { failure = true; message = error.localizedDescription }
    }
  }
}
