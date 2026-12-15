import SwiftUI

/// Format when not editing; keep ordinary text editing and caret behavior while focused.
struct LedgerMoneyTextField: View {
  let title: String
  @Binding var text: String
  @FocusState private var focused: Bool
  init(_ title: String, text: Binding<String>) { self.title = title; _text = text }
  var body: some View {
    TextField(title, text: Binding(get: { focused ? text : MoneyInput.grouped(text) }, set: { text = $0 }))
      .monospacedDigit().focused($focused)
      .onChange(of: focused) { _, editing in
        if editing { text = MoneyInput.editable(text) }
      }
  }
}

struct WanAmountLabel: View {
  let text: String
  var body: some View {
    if let value = MoneyInput.wanLabel(text) {
      Text(value).font(.system(size: 13, weight: .semibold)).monospacedDigit()
        .foregroundStyle(Palette.accent).lineLimit(1).minimumScaleFactor(0.8)
        .accessibilityLabel("折合" + value)
    }
  }
}

struct LedgerMoneyInput: View {
  let title: String
  @Binding var text: String
  var emphasized: Bool
  init(_ title: String, text: Binding<String>, emphasized: Bool = false) {
    self.title = title; _text = text; self.emphasized = emphasized
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack(alignment: .firstTextBaseline, spacing: 5) {
        Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.muted)
        Spacer(minLength: 0)
        WanAmountLabel(text: text).layoutPriority(1)
      }
      LedgerMoneyTextField(title, text: $text).labelsHidden().textFieldStyle(LedgerTextFieldStyle(emphasized: emphasized))
    }.padding(.vertical, 3)
  }
}
