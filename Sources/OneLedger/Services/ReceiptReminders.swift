import Foundation
import LedgerCore
import UserNotifications

@MainActor final class ReceiptReminders {
  static let shared = ReceiptReminders()
  private var revision = 0
  private var pendingTask: Task<Void, Never>?
  private var enabled: Bool {
    Bundle.main.bundleIdentifier == "app.oneledger.mac" && ProcessInfo.processInfo.environment["ONELEDGER_DATA_DIR"] == nil
  }
  func authorize() async throws {
    guard enabled else { throw LedgerError.invalid("测试账本不发送系统通知；请在正式应用中启用提醒。") }
    guard try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) else {
      throw LedgerError.invalid("未获得通知权限。请在系统设置中允许 OneLedger 通知，或取消勾选提醒后保存。")
    }
  }
  func synchronize(_ ledger: Ledger, onFailure: @escaping (String) -> Void = { _ in }) {
    guard enabled else { return }
    revision += 1
    let current = revision
    let previous = pendingTask
    pendingTask = Task {
      await previous?.value
      guard current == revision else { return }
      let center = UNUserNotificationCenter.current()
      let pending = await center.pendingNotificationRequests()
      guard current == revision else { return }
      center.removePendingNotificationRequests(withIdentifiers: pending.filter { $0.identifier.hasPrefix("oneledger.receipt.") }.map(\.identifier))
      // The confirmation/deferral workflow has been retired. Cancel its old notifications.
    }
  }
}
