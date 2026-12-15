import AppKit
import LedgerCore
import SwiftUI

struct ICloudBackupView: View {
  let store: LedgerStore
  @State private var busy = false
  @State private var savedURL: URL?
  @State private var failure: String?

  var body: some View {
    Panel("iCloud 云盘备份") {
      Text("按备份月份保存全部账本、原图和分类设置。")
        .font(.callout).foregroundStyle(.secondary)
      HStack {
        Button("备份到 iCloud", systemImage: "icloud.and.arrow.up") { backup() }
          .buttonStyle(LedgerButtonStyle(prominent: true)).disabled(busy || !store.ready)
        if let savedURL {
          Button("查看备份", systemImage: "folder") {
            NSWorkspace.shared.activateFileViewerSelecting([savedURL])
          }.buttonStyle(LedgerButtonStyle())
        }
      }
      if busy { ProgressView("正在备份并校验…").controlSize(.small) }
      if let failure {
        Label(failure, systemImage: "exclamationmark.circle")
          .foregroundStyle(.orange).font(.callout).textSelection(.enabled)
      } else if let savedURL {
        Label("已保存到 \(savedURL.deletingLastPathComponent().lastPathComponent)，由 iCloud 同步。",
          systemImage: "checkmark.circle").foregroundStyle(.teal).font(.callout)
      }
    }
  }

  private func backup() {
    let ledger = store.ledger, folder = store.folder, day = Day.today
    let drive = FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
    busy = true; failure = nil; savedURL = nil
    Task { @MainActor in
      defer { busy = false }
      do {
        savedURL = try await Task.detached(priority: .utility) {
          // Never create a local substitute when iCloud Drive is unavailable.
          guard try drive.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
            throw LedgerError.invalid("请先开启 iCloud 云盘")
          }
          return try MonthlyBackup.write(LedgerBackup.capture(ledger, folder: folder), to: drive, day: day)
        }.value
      } catch {
        failure = "备份未完成。请确认 iCloud 云盘已开启并允许访问。\n" + error.localizedDescription
      }
    }
  }
}
