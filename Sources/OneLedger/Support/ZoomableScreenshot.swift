import AppKit
import ImageIO
import SwiftUI

struct ZoomableScreenshot: NSViewRepresentable {
  let url: URL
  @Binding var zoom: Double
  func makeCoordinator() -> Coordinator { Coordinator(zoom: $zoom) }
  func makeNSView(context: Context) -> ScreenshotScrollView {
    let view = ScreenshotScrollView()
    context.coordinator.attach(view)
    return view
  }
  func updateNSView(_ view: ScreenshotScrollView, context: Context) {
    context.coordinator.zoom = $zoom
    context.coordinator.load(url, into: view)
    if abs(view.magnification - zoom) > 0.001 {
      view.zoomAroundCenter(to: zoom)
    }
  }
  static func dismantleNSView(_ view: ScreenshotScrollView, coordinator: Coordinator) {
    coordinator.task?.cancel(); coordinator.observation?.invalidate()
  }
  @MainActor final class Coordinator {
    var zoom: Binding<Double>
    var observation: NSKeyValueObservation?
    var task: Task<Void, Never>?
    private var url: URL?
    init(zoom: Binding<Double>) { self.zoom = zoom }
    func attach(_ view: ScreenshotScrollView) {
      observation = view.observe(\.magnification) { [weak self, weak view] _, _ in
        DispatchQueue.main.async { [weak self, weak view] in
          guard let self, let view, abs(self.zoom.wrappedValue - view.magnification) > 0.001 else { return }
          self.zoom.wrappedValue = view.magnification
        }
      }
    }
    func load(_ url: URL, into view: ScreenshotScrollView) {
      guard self.url != url else { return }
      self.url = url; task?.cancel(); view.imageView.image = nil
      task = Task { [weak view] in
        let cg = await Task.detached(priority: .userInitiated) {
          guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil as CGImage? }
          return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 4000
          ] as CFDictionary)
        }.value
        guard !Task.isCancelled, let view else { return }
        view.imageView.image = cg.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
      }
    }
  }
}

/// Native magnification handles trackpad pinches and keeps normal two-finger scrolling.
@MainActor final class ScreenshotScrollView: NSScrollView {
  let imageView = NSImageView()
  private var viewport = NSSize.zero
  private var centerBeforeResize: NSPoint?
  override var frame: NSRect {
    get { super.frame }
    set {
      if super.frame.size != newValue.size { rememberCenter() }
      super.frame = newValue
    }
  }
  override func setFrameSize(_ newSize: NSSize) {
    if frame.size != newSize { rememberCenter() }
    super.setFrameSize(newSize)
  }
  init() {
    super.init(frame: .zero)
    allowsMagnification = true; minMagnification = 1; maxMagnification = 4
    hasHorizontalScroller = true; hasVerticalScroller = true
    autohidesScrollers = true; scrollerStyle = .overlay
    drawsBackground = false; borderType = .noBorder
    usesPredominantAxisScrolling = false
    imageView.imageScaling = .scaleProportionallyUpOrDown
    imageView.imageAlignment = .alignCenter
    imageView.setAccessibilityLabel("截图全图，支持双指缩放与滚动")
    documentView = imageView
  }
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
  override func layout() {
    super.layout()
    let size = contentView.frame.size
    guard size.width > 0, size.height > 0, viewport != size else { return }
    let old = imageView.bounds
    let visible = documentVisibleRect
    let center = centerBeforeResize ?? NSPoint(x: old.width > 0 ? visible.midX / old.width : 0.5,
                                             y: old.height > 0 ? visible.midY / old.height : 0.5)
    centerBeforeResize = nil
    viewport = size
    imageView.frame = NSRect(origin: .zero, size: size)
    let now = documentVisibleRect
    contentView.scroll(to: NSPoint(x: center.x * size.width - now.width / 2,
                                 y: center.y * size.height - now.height / 2))
    reflectScrolledClipView(contentView)
  }
  func zoomAroundCenter(to value: Double) {
    let bounds = contentView.bounds
    setMagnification(min(max(value, minMagnification), maxMagnification),
                     centeredAt: NSPoint(x: bounds.midX, y: bounds.midY))
  }
  private func rememberCenter() {
    guard centerBeforeResize == nil else { return }
    let bounds = imageView.bounds
    let visible = documentVisibleRect
    centerBeforeResize = NSPoint(x: bounds.width > 0 ? visible.midX / bounds.width : 0.5,
                                 y: bounds.height > 0 ? visible.midY / bounds.height : 0.5)
  }
}
