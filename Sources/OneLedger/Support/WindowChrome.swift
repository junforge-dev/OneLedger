import SwiftUI

struct LedgerWindowChrome: ViewModifier {
  @ViewBuilder func body(content: Content) -> some View {
    if #available(macOS 15.0, *) {
      content.toolbarVisibility(.hidden, for: .windowToolbar)
    } else {
      content.toolbar(.hidden, for: .windowToolbar)
    }
  }
}

struct LedgerWindowDrag: ViewModifier {
  @ViewBuilder func body(content: Content) -> some View {
    if #available(macOS 15.0, *) {
      content.contentShape(Rectangle()).gesture(WindowDragGesture())
        .allowsWindowActivationEvents(true)
    } else {
      content
    }
  }
}
