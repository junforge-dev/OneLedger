import Foundation
import LedgerCore
import Observation

@MainActor @Observable final class ImportSession {
  var images: [ReviewImage] = [] { didSet { persist() } }
  var owner: UUID
  var date = Date() { didSet { persist() } }
  var reviewed = false
  var busy = false
  var status = ""
  var issue = ""
  var selected: UUID?
  @ObservationIgnored private var task: Task<Void, Never>?

  @ObservationIgnored private var draft: ImportDraftStorage?
  @ObservationIgnored private var restoring = false
  private let classifier: FundClassifier?
  private let categories: () -> [String]
  init(owner: UUID, classifier: FundClassifier? = nil, categories: @escaping () -> [String] = { [] }, draft: ImportDraftStorage? = nil, date: Date = Date()) {
    self.owner = owner; self.classifier = classifier; self.categories = categories
    self.date = date; self.draft = draft
    restoring = true
    do {
      if let saved = try draft?.load() {
        images = saved.images; self.date = saved.date
        selected = saved.images.contains { $0.id == saved.selected } ? saved.selected : saved.images.first?.id
        status = "已恢复未完成的核对草稿"
      }
    } catch { issue = error.localizedDescription }
    restoring = false
  }

  private func persist() {
    guard !restoring, let draft else { return }
    do { try draft.save(ImportDraft(owner: owner, month: draft.month, date: date, images: images, selected: selected)) }
    catch { issue = "草稿保存失败：" + error.localizedDescription }
  }
  func discard() {
    task?.cancel(); task = nil; busy = false
    images = []; selected = nil; reviewed = false; status = ""; issue = ""
  }
  func removeImage(_ id: UUID) {
    guard !busy, let index = images.firstIndex(where: { $0.id == id }) else { return }
    images.remove(at: index)
    if selected == id { selected = images.isEmpty ? nil : images[min(index, images.count - 1)].id }
    reviewed = false; issue = ""
    status = images.isEmpty ? "" : "已选 \(images.count) 张图片 · 请逐张核对"
  }

  struct ReviewState: Equatable {
    var id: UUID
    var account: String
    var rows: [ReviewRow]
    var pension: String
  }
  var reviewState: [ReviewState] {
    images.map { ReviewState(id: $0.id, account: $0.account, rows: $0.rows, pension: "\($0.isPensionDetails)|\($0.pensionTotal)|\($0.pensionGain)|\($0.pensionCash)|\($0.pensionAsset?.uuidString ?? "")") }
  }

  /// Detach the old window without letting its last binding updates clear a saved draft.
  func retirePreservingDraft() {
    draft = nil
    reset(owner: owner)
  }

  func reset(owner: UUID) {
    task?.cancel()
    task = nil
    images = []
    self.owner = owner
    reviewed = false
    busy = false
    selected = nil
    status = ""
    issue = ""
  }

  func read(_ urls: [URL]) {
    guard !busy else { return }
    guard urls.allSatisfy(\.isFileURL) else {
      issue = "请选择本机图片文件"
      return
    }
    busy = true
    reviewed = false
    issue = ""
    task = Task { @MainActor in
      if let classifier, classifier.preferences.online {
        status = "正在更新公共基金目录…"
        await classifier.refresh()
      }
      for (i, url) in urls.enumerated() {
        if Task.isCancelled { return }
        status = "识别 \(i + 1) / \(urls.count) · \(url.lastPathComponent)"
        do {
          let parsed = try await Task.detached(priority: .userInitiated) {
            ScreenshotParser.parse(try ScreenshotOCR.recognize(url))
          }.value
          if Task.isCancelled { return }
          if images.contains(where: { $0.parsed.document.hash == parsed.document.hash }) {
            continue
          }
          var image = ReviewImage(url: url, parsed: parsed)
          if let classifier {
            for i in image.rows.indices { classifier.classify(&image.rows[i], categories: categories()) }
          }
          images.append(image)
          if selected == nil { selected = image.id }
        } catch {
          if Task.isCancelled { return }
          issue += "\(url.lastPathComponent)：\(error.localizedDescription)\n"
        }
      }
      busy = false
      status = "识别完成 · \(images.count) 张图片 · 请逐张核对"
      task = nil
    }
  }
}
