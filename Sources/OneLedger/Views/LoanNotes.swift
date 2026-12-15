import AppKit
import LedgerCore
import SwiftUI
import UniformTypeIdentifiers

struct CounterpartyField: View {
  let store: LedgerStore
  let owner: UUID
  @Binding var person: String
  var title = "往来对象"
  @State private var choosing = false
  var body: some View {
    let names = store.counterparties(owner: owner)
    VStack(alignment: .leading, spacing: 7) {
      HStack {
        Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
        Spacer()
        if !names.isEmpty {
          Button("选择联系人", systemImage: "person.crop.circle") { choosing = true }
            .font(.system(size: 13, weight: .medium)).buttonStyle(.plain)
            .foregroundStyle(Palette.accent).padding(.vertical, 5)
            .accessibilityLabel("选择已有联系人")
            .popover(isPresented: $choosing, arrowEdge: .bottom) {
              CounterpartyPicker(names: names, selected: person) { name in
                person = name; choosing = false
              } dismiss: { choosing = false }
            }
        }
      }
      TextField(title, text: $person).labelsHidden().textFieldStyle(LedgerTextFieldStyle())
    }.padding(.vertical, 3)
  }
}
struct LoanNotesFields: View {
  @Binding var note: String
  @Binding var attachments: [URL]
  var showsTitle = true
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if showsTitle { Text("备注与凭证").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary) }
      TextEditor(text: $note).font(.callout).scrollContentBackground(.hidden).padding(9)
        .frame(minHeight: 86, maxHeight: 120).background(.background, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.12)))
        .accessibilityLabel("借贷备注")
      Button("添加截图", systemImage: "photo.badge.plus") {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
          for url in panel.urls where !attachments.contains(url) { attachments.append(url) }
        }
      }
      ForEach(attachments, id: \.self) { url in
        HStack {
          Image(systemName: "photo").foregroundStyle(Palette.accent)
          Text(url.lastPathComponent).lineLimit(1).font(.caption)
          Spacer()
          Button("移除") { attachments.removeAll { $0 == url } }.buttonStyle(.plain).font(.caption)
        }
      }
    }.padding(.vertical, 4)
  }
}
struct LoanAttachmentStrip: View {
  let store: LedgerStore
  let hashes: [String]
  @State private var preview: ScreenshotPreviewItem?
  var body: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 10) {
        ForEach(Array(hashes.enumerated()), id: \.element) { index, hash in
          if let url = store.sourceURL(hash) {
            Button { preview = ScreenshotPreviewItem(url: url, title: "借贷凭证 · 截图 \(index + 1)") } label: {
              VStack(spacing: 5) {
                ScreenshotPreview(url: url, maxPixels: 256).frame(width: 90, height: 76)
                  .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                Text("截图 \(index + 1)").font(.caption).foregroundStyle(.secondary)
              }
            }.buttonStyle(.plain)
          }
        }
      }
    }.sheet(item: $preview) { ScreenshotFullPreview(item: $0) }
  }
}
struct LoanNotesEditor: View {
  let store: LedgerStore
  let loan: Loan
  @Environment(\.dismiss) private var dismiss
  @State private var note: String
  @State private var attachments: [URL] = []
  @State private var issue = ""
  init(store: LedgerStore, loan: Loan) { self.store = store; self.loan = loan; _note = State(initialValue: loan.note) }
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text(loan.person + " · 备注与附件").font(.title2.weight(.semibold))
      ScrollView {
        LoanNotesFields(note: $note, attachments: $attachments)
        if let hashes = loan.attachmentSources { LoanAttachmentStrip(store: store, hashes: hashes) }
      }
      if !issue.isEmpty { Text(issue).font(.caption).foregroundStyle(.red) }
      HStack {
        Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
        Spacer()
        Button("保存") {
          guard var current = store.ledger.loans.first(where: { $0.id == loan.id }) else { issue = "这笔记录已不存在"; return }
          current.note = note
          do { try store.saveLoan(current, attachments: attachments); dismiss() }
          catch { issue = error.localizedDescription }
        }.buttonStyle(LedgerButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
      }
    }.padding(24).frame(width: 520, height: 460).buttonStyle(LedgerButtonStyle())
  }
}
