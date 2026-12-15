import SwiftUI

struct BookEditor: View {
  let store: LedgerStore
  var onCreated: () -> Void = {}
  @Environment(\.dismiss) private var dismiss
  @State private var name = ""
  @State private var issue = ""
  @FocusState private var focused: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 22) {
      Label("添加账本", systemImage: "book.closed.fill").font(.title2.weight(.semibold))
      Text("例如“我的账本”或“太太的账本”。资产、借贷和截图导入都会归属当前账本。")
        .font(.callout).foregroundStyle(.secondary).lineSpacing(5)
      LedgerInput("账本名称", text: $name).focused($focused)
      if !issue.isEmpty { Text(issue).font(.callout).foregroundStyle(.red) }
      HStack {
        Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
        Spacer()
        Button("创建并切换") {
          do { try store.createBook(name); onCreated(); dismiss() }
          catch { issue = error.localizedDescription }
        }
          .buttonStyle(LedgerButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
          .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
    }.padding(28).frame(width: 420).buttonStyle(LedgerButtonStyle())
      .onAppear { focused = true }
  }
}
