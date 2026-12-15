import AppKit
import LedgerCore
import SwiftUI
import UniformTypeIdentifiers

struct ImportView: View {
  let store: LedgerStore
  let month: String
  var onCommitted: () -> Void
  @Bindable private var session: ImportSession
  init(store: LedgerStore, month: String, onCommitted: @escaping () -> Void = {}) {
    self.store = store; self.month = month; self.onCommitted = onCommitted
    self.session = store.importSession(month: month)
  }
  @State private var discarding = false
  @State private var preview: ScreenshotPreviewItem?
  private var validPlan: Bool { (try? store.prepareImport(session.images, owner: session.owner, date: session.date.ledgerDay)) != nil }
  private var dateInMonth: Bool { session.date.ledgerDay.hasPrefix(month + "-") }
  var body: some View {
    ScrollViewReader { proxy in
    ScrollView {
      VStack(alignment: .leading, spacing: 24) {
        HStack {
          Text(store.scopeName).font(LedgerTypography.name).lineLimit(1)
          Spacer()
          if !session.images.isEmpty {
            Button("清空草稿") { discarding = true }.disabled(session.busy)
          }
          Button("粘贴截图", systemImage: "doc.on.clipboard") { pasteScreenshots() }
            .buttonStyle(LedgerButtonStyle()).disabled(session.busy)
          Button("选择截图", systemImage: "plus") { choose() }
            .buttonStyle(LedgerButtonStyle(prominent: true)).disabled(session.busy)
        }
        if !session.images.isEmpty {
          LedgerDateField("估值日期", selection: $session.date, upperBound: Day.date(min(Day.monthEnd(month), Day.today))).frame(width: 240)
        }
        if !dateInMonth { Text("请选择 " + month + " 内的估值日期").foregroundStyle(.red) }
        Panel(
          session.images.isEmpty ? "添加持仓截图" : "已选 \(session.images.count) 张截图",
          subtitle: "PNG · JPEG · HEIC"
        ) {
          if session.images.isEmpty {
            EmptyCard(
              title: session.busy ? "正在识别，请稍候" : "将截图拖到这里",
              detail: "同一账本、同一天的截图可批量导入。",
              icon: "photo.on.rectangle")
          }
          ScrollView(.horizontal) {
            HStack(spacing: 12) {
              ForEach(session.images) { image in
                Button {
                  session.selected = image.id
                } label: {
                  VStack {
                    ScreenshotPreview(url: image.url, maxPixels: 280).frame(width: 100, height: 90)
                    Text(image.displayName).font(.caption).lineLimit(1)
                    Text("\(image.rows.filter(\.enabled).count) 项").font(.caption)
                    if !image.problems.isEmpty {
                      Label("待修正", systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.orange)
                    } else if !image.account.isEmpty {
                      Text(image.account).font(.caption).foregroundStyle(.secondary)
                    }
                  }.padding(8).background(
                    session.selected == image.id
                      ? Palette.accent.opacity(0.10) : Color.secondary.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain)
                  .highPriorityGesture(TapGesture(count: 2).onEnded {
                    session.selected = image.id
                    preview = ScreenshotPreviewItem(url: image.url, title: image.displayName)
                  })

                  .overlay(alignment: .topTrailing) {
                    if session.selected == image.id {
                      Button { session.removeImage(image.id) } label: {
                        Image(systemName: "trash").foregroundStyle(.red).padding(7)
                      }.buttonStyle(.plain).background(.regularMaterial, in: Circle())
                        .accessibilityLabel("删除截图 " + image.displayName).disabled(session.busy).padding(4)
                    }
                  }
              }
            }
          }
          if !session.status.isEmpty {
            Text(session.status).font(.callout).foregroundStyle(.secondary)
          }
        }.dropDestination(for: URL.self) { urls, _ in
          session.read(urls)
          return true
        }
        if session.missingAccounts > 0 {
          Panel("为 \(session.missingAccounts) 张截图补充平台（可选）") {
            Text("同名基金按截图累计，账户名称可选填。")
              .font(.callout).foregroundStyle(.secondary)
            HStack {
              ForEach(["支付宝", "招行", "微信", "京东金融"], id: \.self) { platform in
                Button(platform) { session.fillMissingAccounts(platform) }
              }
              Spacer()
            }
          }
        }
        if let image = session.images.first(where: { $0.id == session.selected }) {
          ImportImageReview(store: store, image: $session.images.identifiedElement(image), preview: {
            preview = ScreenshotPreviewItem(url: image.url, title: image.displayName)
          }) {
            session.removeImage(image.id)
          }.id(image.id)
        }
        if !session.images.isEmpty, dateInMonth, session.problems.isEmpty {
          ImportChangesView(store: store, images: session.images, owner: session.owner, date: session.date.ledgerDay)
        }
        if !session.issue.isEmpty { Text(session.issue).foregroundStyle(.red) }
      }.padding(28)
    }.safeAreaInset(edge: .bottom, spacing: 0) {
      if !session.images.isEmpty {
        VStack(alignment: .leading, spacing: 12) {
          if let problem = session.problems.first {
            HStack {
              Label("还有 \(session.problems.count) 处待补充 · " + problem.message, systemImage: "exclamationmark.circle")
                .font(.callout).foregroundStyle(.orange).lineLimit(2)
              Spacer()
              Button("前往补充") {
                session.selected = problem.image
                DispatchQueue.main.async { withAnimation { proxy.scrollTo(problem.row.map { AnyHashable($0) } ?? AnyHashable("review"), anchor: .top) } }
              }
            }
          }
          Toggle("已核对全部选中项目的名称、份额、金额、估值日期", isOn: $session.reviewed)
          HStack {
            Text("已选 \(session.selectedCount) 项")

              .font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button("确认入账") { commit() }.buttonStyle(LedgerButtonStyle(prominent: true)).disabled(
              !session.canCommit || !dateInMonth || !validPlan)
          }
        }.padding(.horizontal, 28).padding(.vertical, 16).background(.bar)
      }
    }
    }.confirmationDialog("清空尚未入账的截图草稿？", isPresented: $discarding, titleVisibility: .visible) {
      Button("清空草稿", role: .destructive) { session.discard() }
      Button("取消", role: .cancel) {}
    } message: { Text("已入账的资产和该月上传的截图保持不变。") }
      .sheet(item: $preview) { ScreenshotFullPreview(item: $0) }
      .onChange(of: session.reviewState) { _, _ in session.reviewed = false; session.issue = "" }.onChange(
      of: session.owner
    ) { _, _ in session.reviewed = false }.onChange(of: session.date) { _, _ in
      session.reviewed = false
    }
  }
  private func pasteScreenshots() {
    guard let images = NSPasteboard.general.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage], !images.isEmpty else {
      session.issue = "剪贴板中没有图片，请先复制持仓截图。"
      return
    }
    do {
      let folder = FileManager.default.temporaryDirectory.appendingPathComponent("OneLedgerClipboard", isDirectory: true)
      let urls = try ClipboardScreenshots.prepare(images, in: folder)
      session.read(urls)
    } catch { session.issue = error.localizedDescription }
  }
  private func choose() {
    let p = NSOpenPanel()
    p.allowedContentTypes = [.png, .jpeg, .heic, .tiff]
    p.allowsMultipleSelection = true
    if p.runModal() == .OK { session.read(p.urls) }
  }
  private func commit() {
    guard session.canCommit, dateInMonth else { return }
    do {
      let result = try store.commitImport(
        session.images, owner: session.owner, date: session.date.ledgerDay)
      session.images = []
      session.selected = nil
      session.reviewed = false
      session.status = "已录入 \(result.added) 项，跳过 \(result.duplicates) 项重复记录"
      session.issue = ""
      onCommitted()
    } catch { session.issue = error.localizedDescription }
  }
}
