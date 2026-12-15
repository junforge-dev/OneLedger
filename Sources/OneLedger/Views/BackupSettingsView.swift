import AppKit
import UniformTypeIdentifiers
import LedgerCore
import SwiftUI

struct BackupSettingsView: View {
  let store: LedgerStore
  private struct Preview {
    let archive: LedgerBackup
    let baseline: Data
    let filename: String
  }
  @State private var preview: Preview?
  @State private var safety: URL?
  @State private var progress: String?
  @State private var message = ""
  @State private var failure = false
  private let archiveType = UTType(filenameExtension: "oneledger", conformingTo: .json)!

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      Panel("本地完整备份") {
        Text("包含全部账本、原图和分类设置。恢复前会自动备份当前数据。")
          .font(.callout).foregroundStyle(.secondary)
        HStack {
          Button("导出备份", systemImage: "square.and.arrow.up") { export() }
            .buttonStyle(LedgerButtonStyle(prominent: true))
          Button("恢复备份", systemImage: "square.and.arrow.down") { chooseBackup() }
            .buttonStyle(LedgerButtonStyle())
        }.disabled(!store.ready)
        if let progress { ProgressView(progress).controlSize(.small) }
        if !message.isEmpty {
          Label(message, systemImage: failure ? "exclamationmark.circle" : "checkmark.circle")
            .font(.callout).foregroundStyle(failure ? Color.orange : .teal).textSelection(.enabled)
        }
        if let safety {
          Button("查看恢复前备份", systemImage: "folder") {
            NSWorkspace.shared.activateFileViewerSelecting([safety])
          }.buttonStyle(LedgerButtonStyle())
        }
      }
      ICloudBackupView(store: store)
      ExcelSettingsView(store: store)
      Button("打开本地数据文件夹", systemImage: "folder") { NSWorkspace.shared.open(store.folder) }
        .buttonStyle(.plain).foregroundStyle(.secondary)
    }.disabled(progress != nil)
      .confirmationDialog("用此备份替换全部账本？",
        isPresented: Binding(get: { preview != nil }, set: { if !$0 { preview = nil } }),
        titleVisibility: .visible, presenting: preview) { item in
          Button("备份并替换全部账本", role: .destructive) {
            do {
              safety = try store.restore(item.archive, matching: item.baseline)
              failure = false
              message = "恢复完成，已保留恢复前的备份。"
            } catch { failure = true; message = error.localizedDescription }
          }
          Button("取消", role: .cancel) {}
        } message: { item in
          let ledger = item.archive.ledger
          Text("\(item.filename)\n\(ledger.people.count) 个账本 · \(ledger.assets.count) 项资产 · \(ledger.loans.count) 笔借贷 · \(item.archive.images.count) 张原图\n\(ledger.people.map(\.name).joined(separator: "、"))")
        }
  }

  private func export() {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [archiveType]
    panel.nameFieldStringValue = "OneLedger-\(Day.today).oneledger"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    let ledger = store.ledger, folder = store.folder
    progress = "正在导出备份…"; message = ""
    Task { @MainActor in
      defer { progress = nil }
      do {
        try await Task.detached(priority: .utility) {
          try LedgerBackup.capture(ledger, folder: folder).write(to: url)
        }.value
        failure = false; message = "已导出 " + url.lastPathComponent
      } catch { failure = true; message = error.localizedDescription }
    }
  }

  private func chooseBackup() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [archiveType]
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    guard panel.runModal() == .OK, let url = panel.url else { return }
    let ledger = store.ledger
    progress = "正在校验备份…"; message = ""
    Task { @MainActor in
      defer { progress = nil }
      do {
        preview = try await Task.detached(priority: .utility) {
          try Preview(archive: LedgerBackup.read(from: url), baseline: LedgerExcel.fingerprint(ledger),
            filename: url.lastPathComponent)
        }.value
      } catch { failure = true; message = "无法恢复 " + url.lastPathComponent + "，" + error.localizedDescription }
    }
  }
}
