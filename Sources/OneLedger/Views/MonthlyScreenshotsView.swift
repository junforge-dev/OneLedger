import AppKit
import LedgerCore
import SwiftUI

struct MonthlyScreenshotsView: View {
  let store: LedgerStore
  let owner: UUID
  let month: String
  @Environment(\.dismiss) private var dismiss
  @State private var importing: Bool
  init(store: LedgerStore, owner: UUID, month: String) {
    self.store = store
    self.owner = owner
    self.month = month
    _importing = State(initialValue: store.ledger.screenshots(owner: owner, month: month).isEmpty)
  }
  @State private var deleting: [AssetScreenshot] = []
  @State private var selected: Set<String> = []
  @State private var confirmsDelete = false
  @State private var issue = ""
  @State private var preview: ScreenshotPreviewItem?
  private var images: [AssetScreenshot] { store.ledger.screenshots(owner: owner, month: month) }
  private var selectedImages: [AssetScreenshot] { images.filter { selected.contains($0.id) } }
  private var affectedCount: Int { Set(deleting.flatMap { store.ledger.screenshotValuations($0).map(\.id) }).count }
  private var removesMergedPension: Bool {
    let hashes = Set(deleting.map(\.source))
    let ids = Set(store.ledger.assets.filter { $0.owner == owner }.map(\.id))
    return (store.ledger.pensionSnapshots ?? []).contains {
      ids.contains($0.asset) && $0.date.hasPrefix(month + "-") && $0.imageSources.count > 1
        && !hashes.isDisjoint(with: $0.imageSources)
    }
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 16) {
        if importing && !images.isEmpty {
          Button("返回截图", systemImage: "chevron.left") { importing = false }
        }
        Text(month + (importing ? " · 导入截图" : " · 资产截图")).font(.title3.weight(.semibold))
        Spacer()
        if !importing {
          if !images.isEmpty {
            Button(selected.count == images.count ? "取消全选" : "全选") {
              selected = selected.count == images.count ? [] : Set(images.map(\.id))
            }
          }
          if !selected.isEmpty {
            Button("删除所选（\(selected.count)）", role: .destructive) {
              deleting = selectedImages; confirmsDelete = true
            }.foregroundStyle(.red)
          }
          Button("导入截图", systemImage: "plus") { importing = true }
            .buttonStyle(LedgerButtonStyle(prominent: true))
        }
        Button(importing ? "关闭" : "完成") { dismiss() }.keyboardShortcut(.cancelAction)
      }.padding(20)
      Divider()
      if importing {
        ImportView(store: store, month: month, onCommitted: { importing = false })
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: 20) {
            if images.isEmpty {
              EmptyCard(title: "该月尚未上传截图", detail: "导入并核对后更新该月资产，截图会保存在这里。", icon: "photo.on.rectangle")
            } else {
              LazyVGrid(columns: [GridItem(.adaptive(minimum: 240, maximum: 340), spacing: 20)], alignment: .leading, spacing: 20) {
                ForEach(images) { image in
                  MonthlyScreenshotCard(store: store, image: image,
                    selected: selected.contains(image.id), toggleSelection: {
                      if selected.contains(image.id) { selected.remove(image.id) } else { selected.insert(image.id) }
                    }, preview: {
                      if let url = store.sourceURL(image.source) {
                        preview = ScreenshotPreviewItem(url: url, title: image.account.isEmpty ? "资产截图" : image.account)
                      }
                    }) {
                    deleting = [image]; confirmsDelete = true
                  }
                }
              }
            }
            if !issue.isEmpty { Text(issue).foregroundStyle(.red) }
          }.padding(24)
        }
      }
    }.frame(minWidth: 850, idealWidth: 1000, minHeight: 620, idealHeight: 760)
      .buttonStyle(LedgerButtonStyle())
      .textFieldStyle(LedgerTextFieldStyle())
      .disclosureGroupStyle(LedgerDisclosureStyle())
      .sheet(item: $preview) { ScreenshotFullPreview(item: $0) }
      .onChange(of: images.map(\.id)) { _, ids in
        selected.formIntersection(ids)
      }
      .confirmationDialog("删除这 \(deleting.count) 张截图？", isPresented: $confirmsDelete, titleVisibility: .visible) {
        Button("删除截图及关联估值", role: .destructive) {
          do {
            try store.deleteScreenshots(deleting)
            selected.subtract(deleting.map(\.id)); deleting = []; issue = ""
          } catch { issue = error.localizedDescription }
        }
        Button("取消", role: .cancel) {}
      } message: {
        Text(affectedCount == 0 ? "这些截图已不提供当前金额，删除后金额保持不变。" :
          "将扣除这些截图提供的金额，重新计算 \(affectedCount) 项 \(month) 估值，其他截图与月份保留。" +
            (removesMergedPension ? "多页养老金明细合并为一份账户估值，需重新导入剩余页。" : ""))
      }
  }
}

private struct MonthlyScreenshotCard: View {
  let store: LedgerStore
  let image: AssetScreenshot
  let selected: Bool
  let toggleSelection: () -> Void
  let preview: () -> Void
  let remove: () -> Void
  @State private var note: String
  @State private var issue = ""
  @State private var hovering = false
  @State private var savedNote: String
  init(store: LedgerStore, image: AssetScreenshot, selected: Bool, toggleSelection: @escaping () -> Void, preview: @escaping () -> Void, remove: @escaping () -> Void) {
    self.store = store; self.image = image; self.remove = remove
    self.selected = selected; self.toggleSelection = toggleSelection
    self.preview = preview
    _note = State(initialValue: image.note); _savedNote = State(initialValue: image.note)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Button(action: preview) {
        ZStack {
          RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.025))
          if let url = store.sourceURL(image.source) {
            ScreenshotPreview(url: url, maxPixels: 640).padding(8)
          } else {
            Image(systemName: "photo").font(.largeTitle).foregroundStyle(.secondary)
          }
        }.frame(height: 220).contentShape(Rectangle())
      }.buttonStyle(.plain)
        .highPriorityGesture(TapGesture(count: 2).onEnded(preview))
        .overlay(alignment: .topLeading) {
          Toggle("选择截图 " + image.account, isOn: Binding(get: { selected }, set: { value in
              if value != selected { toggleSelection() }
            })).toggleStyle(.checkbox).labelsHidden().padding(12)
              .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8)).padding(8)
        }
      HStack {
        Text(image.account.isEmpty ? "资产截图" : image.account).font(.callout.weight(.medium)).lineLimit(1)
        Spacer()
        Button(role: .destructive, action: remove) { Label("删除", systemImage: "trash") }
      }
      TextField("备注（可选）", text: $note, axis: .vertical)
        .lineLimit(2...4).accessibilityLabel("截图备注 " + image.account)
        .onSubmit { saveNote() }
      if !issue.isEmpty { Text(issue).font(.caption).foregroundStyle(.red) }
    }.padding(14).background(.background, in: RoundedRectangle(cornerRadius: 14))
      .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(selected ? Palette.accent : hovering ? Palette.accent.opacity(0.4) : Color.primary.opacity(0.08)))
      .onHover { hovering = $0 }
      .task(id: note) {
        guard note != savedNote else { return }
        do { try await Task.sleep(for: .milliseconds(400)); saveNote() }
        catch { /* A newer edit cancels the pending save. */ }
      }
      .onDisappear { saveNote() }
  }
  private func saveNote() {
    guard note != savedNote,
      store.ledger.screenshots(owner: image.owner, month: image.month).contains(where: { $0.id == image.id }) else { return }
    do { try store.saveScreenshotNote(image, note: note); savedNote = note; issue = "" }
    catch { issue = error.localizedDescription }
  }
}
