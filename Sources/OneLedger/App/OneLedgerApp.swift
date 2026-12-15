import AppKit
import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
  func applicationDidFinishLaunching(_ notification: Notification) {
    AppAppearance.shared.applyAppearance()
    UNUserNotificationCenter.current().delegate = self
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
  }
  func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
    completionHandler([.banner, .sound])
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
@main struct OneLedgerApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
  @State private var store = LedgerStore()
  @Environment(\.openWindow) private var openWindow
  var body: some Scene {
    WindowGroup("OneLedger", id: "main") {
      ContentView(store: store).id(store.restoreRevision).frame(minWidth: 980, minHeight: 660)
        .tint(Palette.accent).controlSize(.large).buttonStyle(LedgerButtonStyle())
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in store.refreshDay() }
    }.windowStyle(.hiddenTitleBar).defaultSize(width: 1240, height: 850)
      .commands {
        CommandGroup(replacing: .newItem) {
          Button("打开主窗口") {
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "main")
          }.keyboardShortcut("n")
        }
      }
    Settings {
      SettingsView(store: store)
        .tint(Palette.accent).controlSize(.large).buttonStyle(LedgerButtonStyle())
    }.windowResizability(.contentSize)
  }
}
