import Charts
import LedgerCore
import SwiftUI

enum Palette {
  static var receivable: Color { LedgerTheme.ocean.color }
  static var payable: Color { LedgerTheme.amber.color }
  static var accent: Color { AppAppearance.shared.theme.color }
  static var buttonAccent: Color { AppAppearance.shared.theme.solidColor }
  static func gain(_ amount: Int64?) -> Color {
    guard let amount else { return .secondary }
    return amount > 0 ? LedgerTheme.rose.color : amount < 0 ? LedgerTheme.jade.color : .primary
  }
  static func category(_ value: String) -> Color {
    switch value {
    case "纳斯达克": return LedgerTheme.violet.color
    case "海外": return LedgerTheme.amber.color
    case "消费": return LedgerTheme.rose.color
    case "科技": return LedgerTheme.ocean.color
    case "债券": return LedgerTheme.jade.color
    case "医疗": return Color.ledgerPair(0x8437A4, 0xD7A1FA)
    case "新能源": return Color.ledgerPair(0x54711E, 0xB4DA7A)
    default: return muted
    }
  }
}
struct LedgerButtonStyle: ButtonStyle {
  var prominent = false
  @Environment(\.isEnabled) private var enabled
  func makeBody(configuration: Configuration) -> some View {
    LedgerButtonSurface(configuration: configuration, prominent: prominent, enabled: enabled)
  }
}
private struct LedgerButtonSurface: View {
  let configuration: ButtonStyle.Configuration
  let prominent: Bool
  let enabled: Bool
  @State private var hovered = false
  var body: some View {
    configuration.label
      .font(.system(size: 14, weight: .medium))
      .padding(.horizontal, 15).frame(minHeight: 36)
      .foregroundStyle(
        prominent ? Color.white : configuration.role == .destructive ? LedgerTheme.rose.color : Palette.ink
      )
      .background {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
          .fill(prominent ? Palette.buttonAccent : Palette.control)
          .shadow(color: prominent ? Palette.buttonAccent.opacity(0.19) : Palette.shadow, radius: prominent ? 4 : 2, y: 2)
          .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
              .fill(Color.black.opacity(hovered && enabled ? 0.07 : 0))
          }
      }
      .overlay {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
          .strokeBorder(prominent ? Color.white.opacity(0.12) : Palette.border, lineWidth: 1)
      }
      .opacity(enabled ? (configuration.isPressed ? 0.72 : 1) : 0.4)
      .contentShape(RoundedRectangle(cornerRadius: 9))
      .onHover { hovered = $0 }
      .animation(.easeOut(duration: 0.12), value: hovered)
  }
}
struct Panel<Content: View>: View {
  let title: String
  var subtitle: String?
  @ViewBuilder var content: Content
  init(_ title: String, subtitle: String? = nil, @ViewBuilder content: () -> Content) {
    self.title = title
    self.subtitle = subtitle
    self.content = content()
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text(title).font(.system(size: 15, weight: .semibold))
        Spacer()
        if let subtitle { Text(subtitle).font(LedgerTypography.context).foregroundStyle(.secondary) }
      }
      content
    }.padding(18).ledgerCard()
  }
}
struct Metric: View {
  let title: String
  let value: String
  var note: String = ""
  var emphasized = true
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(LedgerTypography.context.weight(.medium)).foregroundStyle(Palette.muted)
      Text(value).font(value == "待补充" || value == "未登记" ? .system(size: 15) :
        emphasized ? LedgerTypography.summaryAmount : LedgerTypography.groupAmount).monospacedDigit()
        .foregroundStyle(value == "待补充" || value == "未登记" ? Color.secondary : emphasized ? Palette.accent : .primary)
        .lineLimit(1).minimumScaleFactor(0.6)
      if !note.isEmpty { Text(note).font(LedgerTypography.context).foregroundStyle(.secondary) }
    }.frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 60, alignment: .center)
      .padding(16).ledgerCard(tint: emphasized ? Palette.accent : nil)
  }
}
struct DetailSection<Content: View>: View {
  let title: String
  @ViewBuilder let content: Content
  @State private var expanded = false
  init(_ title: String, expanded: Bool = false, @ViewBuilder content: () -> Content) {
    self.title = title
    self.content = content()
    _expanded = State(initialValue: expanded)
  }
  var body: some View {
    DisclosureGroup(isExpanded: $expanded) {
      VStack(alignment: .leading, spacing: 16) { content }
        .padding(.top, 14)
    } label: {
      Text(title).font(.system(size: 15, weight: .semibold))
    }.disclosureGroupStyle(LedgerDisclosureStyle())
      .padding(20).frame(maxWidth: .infinity, alignment: .leading)
      .ledgerCard()
  }
}
/// Make disclosure labels behave like desktop rows, including the whitespace.
struct LedgerDisclosureStyle: DisclosureGroupStyle {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  func makeBody(configuration: Configuration) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Button {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) { configuration.isExpanded.toggle() }
      } label: {
        HStack(spacing: 10) {
          LedgerChevron(expanded: configuration.isExpanded)
          configuration.label
          Spacer(minLength: 0)
        }.frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
          .contentShape(Rectangle())
      }.buttonStyle(LedgerDisclosureButtonStyle())
        .accessibilityValue(configuration.isExpanded ? "已展开" : "已收起")
      if configuration.isExpanded { configuration.content }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}
private struct LedgerDisclosureButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    DisclosureRowSurface(configuration: configuration)
  }
}
private struct DisclosureRowSurface: View {
  let configuration: ButtonStyle.Configuration
  @State private var hovered = false
  var body: some View {
    configuration.label.foregroundStyle(.primary)
      .background(Color.primary.opacity(hovered ? 0.045 : 0), in: RoundedRectangle(cornerRadius: 7))
      .opacity(configuration.isPressed ? 0.7 : 1)
      .onHover { hovered = $0 }
  }
}
struct ExpandableCardInteraction: ViewModifier {
  let expanded: Bool
  let toggle: () -> Void
  @State private var hovered = false
  func body(content: Content) -> some View {
    content
      .background(Palette.accent.opacity(hovered ? 0.035 : expanded ? 0.02 : 0),
        in: RoundedRectangle(cornerRadius: 10))
      .contentShape(RoundedRectangle(cornerRadius: 14))
      .onHover { hovered = $0 }
      .onTapGesture(count: 2, perform: toggle)
      .animation(.easeOut(duration: 0.12), value: hovered)
  }
}
struct PageTitle: View {
  let title: String
  var body: some View {
    Text(title).font(.system(size: 23, weight: .semibold)).foregroundStyle(Palette.ink)
      .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading).accessibilityAddTraits(.isHeader)
  }
}
struct EmptyCard: View {
  let title: String
  let detail: String
  var icon: String = "tray"
  var body: some View {
    VStack(spacing: 12) {
      Image(systemName: icon).font(.system(size: 25, weight: .light))
        .foregroundStyle(Palette.accent)
        .frame(width: 56, height: 56)
        .background(Palette.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
      Text(title).font(.system(size: 16, weight: .semibold))
      Text(detail).font(.system(size: 13)).foregroundStyle(.secondary)
        .multilineTextAlignment(.center).lineSpacing(5).frame(maxWidth: 380)
    }.frame(maxWidth: .infinity, minHeight: 190).padding(.vertical, 12)
  }
}
struct MoneyLabel: View {
  let value: Int64?
  var body: some View {
    Text(value.map(Money.format) ?? "待补充").monospacedDigit().foregroundStyle(
      value == nil ? .secondary : .primary)
  }
}
struct LedgerSegments<Value: Hashable>: View {
  let title: String
  @Namespace private var indicator
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Binding var selection: Value
  let options: [(Value, String)]
  var body: some View {
    HStack(spacing: 3) {
      ForEach(Array(options.enumerated()), id: \.offset) { _, option in
        Button { selection = option.0 } label: {
          Text(option.1).font(.system(size: 13, weight: selection == option.0 ? .semibold : .regular))
            .foregroundStyle(selection == option.0 ? Palette.accent : Palette.muted)
            .frame(maxWidth: .infinity).frame(height: 32)
            .background {
              if selection == option.0 {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.control)
                  .matchedGeometryEffect(id: "selection", in: indicator)
                  .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
              }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(title + "：" + option.1)
          .accessibilityAddTraits(selection == option.0 ? .isSelected : [])
      }
    }.padding(4).background(Palette.track, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
      .animation(reduceMotion ? nil : .snappy(duration: 0.20), value: selection)
  }
}
struct OwnerPicker: View {
  let store: LedgerStore
  @Binding var owner: UUID
  var body: some View {
    Picker("所属成员", selection: $owner) { ForEach(store.people) { Text($0.name).tag($0.id) } }
  }
}
extension Date {
  var ledgerDay: String {
    let f = DateFormatter()
    f.calendar = Day.calendar
    f.timeZone = .current
    f.dateFormat = "yyyy-MM-dd"
    return f.string(from: self)
  }
}
extension View {
  func ledgerAmountAxis() -> some View {
    chartYAxis {
      AxisMarks(position: .leading) { mark in
        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 4]))
          .foregroundStyle(Color.secondary.opacity(0.2))
        AxisValueLabel {
          if let value = mark.as(Double.self) {
            if abs(value) >= 100_000_000 {
              Text(String(format: "%g亿", value / 100_000_000))
            } else if abs(value) >= 10_000 {
              Text(String(format: "%g万", value / 10_000))
            } else {
              Text(value.formatted(.number.precision(.fractionLength(0...2))))
            }
          }
        }
      }
    }
  }
}

struct LedgerSearchField: View {
  @Binding var text: String
  var placeholder: String
  @FocusState private var focused: Bool
  var body: some View {
    HStack(spacing: 8) {
      Button { focused = true } label: {
        Image(systemName: "magnifyingglass").foregroundStyle(focused ? Palette.accent : Palette.muted)
      }.buttonStyle(.plain).keyboardShortcut("f").accessibilityLabel("聚焦搜索框")
      TextField(placeholder, text: $text).font(.system(size: 14)).textFieldStyle(.plain)
        .focused($focused)
        .onExitCommand {
          if text.isEmpty { focused = false } else { text = "" }
        }
      if !text.isEmpty {
        Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
          .buttonStyle(.plain).accessibilityLabel("清除搜索")
      }
    }.padding(.horizontal, 12).frame(height: 38)
      .ledgerInputSurface(focused: focused)
  }
}
