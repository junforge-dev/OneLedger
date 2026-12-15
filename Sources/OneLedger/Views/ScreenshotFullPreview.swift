import SwiftUI

struct ScreenshotPreviewItem: Identifiable {
  let url: URL
  let title: String
  var id: URL { url }
}

struct ScreenshotFullPreview: View {
  let item: ScreenshotPreviewItem
  @Environment(\.dismiss) private var dismiss
  @State private var zoom = 1.0
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 16) {
        Text(item.title).font(.headline).lineLimit(1)
        Spacer()
        Button("适应窗口") { zoom = 1 }
        Slider(value: $zoom, in: 1...4).frame(width: 140).accessibilityLabel("原图缩放")
        Text("\(Int(zoom * 100))%").monospacedDigit().frame(width: 45)
        Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
      }.padding(16)
      Divider()
      ZoomableScreenshot(url: item.url, zoom: $zoom)
    }.frame(minWidth: 640, idealWidth: 900, minHeight: 560, idealHeight: 720)
      .buttonStyle(LedgerButtonStyle())
  }
}
