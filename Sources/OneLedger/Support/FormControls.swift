import SwiftUI

struct LedgerTextFieldStyle: TextFieldStyle {
  var emphasized = false
  func _body(configuration: TextField<Self._Label>) -> some View {
    InputSurface(emphasized: emphasized) { configuration.textFieldStyle(.plain) }
  }
}
private struct InputSurface<Content: View>: View {
  var emphasized: Bool
  @ViewBuilder var content: Content
  @FocusState private var focused: Bool
  @Environment(\.isEnabled) private var enabled
  var body: some View {
    content.font(.system(size: emphasized ? 15 : 14, weight: emphasized ? .medium : .regular))
      .padding(.horizontal, 12).padding(.vertical, 10)
      .frame(minHeight: 38).focused($focused)
      .ledgerInputSurface(focused: focused)
      .opacity(enabled ? 1 : 0.5)
  }
}
struct LedgerInput: View {
  let title: String
  @Binding var text: String
  var emphasized: Bool
  init(_ title: String, text: Binding<String>, emphasized: Bool = false) {
    self.title = title; _text = text; self.emphasized = emphasized
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
      TextField(title, text: $text).labelsHidden().textFieldStyle(LedgerTextFieldStyle(emphasized: emphasized))
    }.padding(.vertical, 3)
  }
}
struct LedgerDateField: View {
  let title: String
  @Binding var selection: Date
  var upperBound: Date? = nil
  var showsLabel = true
  init(_ title: String, selection: Binding<Date>, upperBound: Date? = nil, showsLabel: Bool = true) {
    self.title = title; _selection = selection; self.upperBound = upperBound; self.showsLabel = showsLabel
  }
  @State private var presented = false
  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      if showsLabel { Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary) }
      Button { presented.toggle() } label: {
        HStack(spacing: 10) {
          Image(systemName: "calendar").foregroundStyle(Palette.accent)
          Text(selection.formatted(.dateTime.year().month().day())).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
          Spacer(minLength: 12)
          Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
        }.font(.system(size: 13)).padding(.horizontal, 12).frame(minHeight: 38)
          .ledgerInputSurface(focused: presented)
      }.buttonStyle(.plain).accessibilityLabel(title).accessibilityValue(selection.ledgerDay)
        .popover(isPresented: $presented, arrowEdge: .bottom) {
          LedgerCalendar(selection: $selection, upperBound: upperBound,
            title: title, onSelect: { presented = false })
        }
    }.padding(.vertical, 3)
  }
}

struct LedgerChoice<Value: Hashable>: View {
  let title: String
  @Binding var selection: Value
  let options: [(Value, String)]
  var showsLabel = true
  @State private var presented = false
  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      if showsLabel { Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary) }
      Button { presented.toggle() } label: {
        HStack {
          Text(options.first { $0.0 == selection }?.1 ?? "请选择").lineLimit(1)
          Spacer(minLength: 6)
          Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
        }.font(.system(size: 13)).padding(.horizontal, 12).frame(minHeight: 38)
          .ledgerInputSurface(focused: presented)
      }.buttonStyle(.plain).accessibilityLabel(title)
        .popover(isPresented: $presented, arrowEdge: .top) {
          ScrollView {
            VStack(spacing: 4) {
              ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                Button { selection = option.0; presented = false } label: {
                  HStack {
                    Text(option.1)
                    Spacer()
                    if selection == option.0 { Image(systemName: "checkmark").foregroundStyle(Palette.accent) }
                  }.font(.system(size: 14)).padding(.horizontal, 12).frame(minHeight: 44)
                    .background(selection == option.0 ? Palette.accent.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }.buttonStyle(LedgerOptionButtonStyle())
                  .accessibilityAddTraits(selection == option.0 ? .isSelected : [])
              }
            }.padding(8)
          }.frame(width: 260, height: min(CGFloat(options.count * 48 + 16), 360)).background(.background)
        }
    }.padding(.vertical, 3)
  }
}

struct LedgerOptionButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View { LedgerOptionSurface(configuration: configuration) }
}
private struct LedgerOptionSurface: View {
  let configuration: ButtonStyle.Configuration
  @State private var hovered = false
  @Environment(\.isEnabled) private var enabled
  var body: some View {
    configuration.label.foregroundStyle(.primary)
      .background(Palette.accent.opacity(hovered ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 8))
      .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.35)
      .onHover { hovered = $0 }
  }
}

struct LedgerIntegerField: View {
  let title: String
  @Binding var value: Int
  let range: ClosedRange<Int>
  let presets: [Int]
  var showsLabel = true
  @State private var input = ""
  @State private var presented = false
  @FocusState private var focused: Bool
  init(_ title: String, value: Binding<Int>, range: ClosedRange<Int>, presets: [Int], showsLabel: Bool = true) {
    self.title = title; _value = value; self.range = range; self.presets = presets; self.showsLabel = showsLabel
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      if showsLabel { Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary) }
      HStack(spacing: 8) {
        TextField(title, text: $input).labelsHidden().textFieldStyle(LedgerTextFieldStyle()).focused($focused)
          .onChange(of: input) { _, text in value = Int(text) ?? (range.lowerBound - 1) }
        if !presets.isEmpty {
        Button { presented.toggle() } label: { Image(systemName: "chevron.down").frame(width: 22, height: 24) }
          .buttonStyle(LedgerButtonStyle()).accessibilityLabel("选择" + title)
          .popover(isPresented: $presented) {
            VStack(alignment: .leading, spacing: 10) {
              Text(title).font(.headline)
              LazyVGrid(columns: Array(repeating: GridItem(.fixed(62)), count: 3), spacing: 8) {
                ForEach(presets, id: \.self) { n in
                  Button(String(n)) { value = n; input = String(n); presented = false }.buttonStyle(LedgerButtonStyle())
                }
              }
            }.padding(16)
          }
        }
      }
      if !input.isEmpty && (Int(input).map { !range.contains($0) } ?? true) {
        Text("请输入 \(range.lowerBound)–\(range.upperBound)").font(.caption).foregroundStyle(.orange)
      }
    }.padding(.vertical, 3).onAppear { input = String(value) }.onChange(of: value) { _, n in
      if (Int(input) ?? (range.lowerBound - 1)) != n { input = String(n) }
    }
  }
}
