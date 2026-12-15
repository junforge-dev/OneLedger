import LedgerCore
import SwiftUI

struct ClassificationSettings: View {
  let store: LedgerStore
  @Bindable var classifier: FundClassifier
  @State private var pendingRemoval: String?
  @State private var name = ""
  @State private var message = ""
  init(store: LedgerStore) { self.store = store; classifier = store.classifier }
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text("用逗号分隔关键词，导入时可调整匹配结果。")
        .font(.callout).foregroundStyle(.secondary).lineSpacing(4)
      Toggle("使用在线基金目录辅助分类", isOn: $classifier.preferences.online)
      Text("从天天基金下载目录，在本机匹配。截图、账户和金额不会上传。")
        .font(.callout).foregroundStyle(.secondary)
      HStack {
        Button(classifier.updating ? "正在更新…" : "更新基金目录") { Task { await classifier.refresh(force: true) } }.disabled(classifier.updating)
        Text(classifier.message).font(.callout).foregroundStyle(.secondary)
      }
      ForEach(store.ledger.categories, id: \.self) { category in
        HStack {
          Circle().fill(Palette.category(category)).frame(width: 7, height: 7)
          Text(category).frame(width: 65, alignment: .leading)
          TextField("匹配关键词", text: Binding(
            get: { classifier.preferences.keywords[category] ?? "" },
            set: { classifier.preferences.keywords[category] = $0 }
          )).textFieldStyle(LedgerTextFieldStyle()).disabled(category == "待分类")
          if category != "待分类" {
            Button { pendingRemoval = category } label: { Image(systemName: "minus.circle") }
              .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("删除分类" + category)
          }
        }
      }
      HStack {
        TextField("添加分类，例如：红利", text: $name).textFieldStyle(LedgerTextFieldStyle())
        Button("添加") {
          let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
          guard !value.isEmpty, !store.ledger.categories.contains(value) else { message = "请填写一个新的分类名称"; return }
          do {
            try store.performUpdate { $0.categories.append(value) }
            classifier.preferences.keywords[value] = value; name = ""; message = ""
          } catch { message = error.localizedDescription }
        }
      }
      if !message.isEmpty { Text(message).font(.callout).foregroundStyle(.secondary) }
    }
    .confirmationDialog("删除分类“" + (pendingRemoval ?? "") + "”及匹配关键词？",
      isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }),
      titleVisibility: .visible, presenting: pendingRemoval) { category in
      Button("删除分类", role: .destructive) { remove(category) }
      Button("取消", role: .cancel) {}
    }
  }
  private func remove(_ category: String) {
    guard !store.ledger.assets.contains(where: { $0.category == category }) else {
      message = "此分类仍有持仓，请先在基金页的投资方向中调整归类。"; return
    }
    do {
      try store.performUpdate { $0.categories.removeAll { $0 == category } }
      classifier.preferences.keywords.removeValue(forKey: category); message = ""
    } catch { message = error.localizedDescription }
  }
}
