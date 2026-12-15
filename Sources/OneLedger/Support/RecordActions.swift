import SwiftUI

struct RecordAction: Identifiable {
  let title: String
  var icon: String = ""
  var destructive = false
  let action: () -> Void
  var id: String { title }
}

/// Larger action rows and explicit destructive colors, also on macOS where native menus ignore the role color.
struct RecordActions: View {
  let label: String
  let actions: [RecordAction]
  @State private var showing = false
  var body: some View {
    Button { showing.toggle() } label: {
      HStack(spacing: 5) {
        Image(systemName: "ellipsis").font(.system(size: 17, weight: .semibold))
        Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
      }.foregroundStyle(Palette.accent).frame(width: 44, height: 36).contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityLabel(label)
      .popover(isPresented: $showing, arrowEdge: .top) {
        VStack(spacing: 3) {
          ForEach(actions) { item in
            Button(role: item.destructive ? .destructive : nil) {
              showing = false
              item.action()
            } label: {
              HStack(spacing: 12) {
                if !item.icon.isEmpty { Image(systemName: item.icon).frame(width: 20) }
                Text(item.title)
                Spacer(minLength: 0)
              }.font(.system(size: 15, weight: .medium))
                .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
            }.buttonStyle(RecordActionStyle(destructive: item.destructive))
          }
        }.padding(8).frame(width: 240)
      }
  }
}

private struct RecordActionStyle: ButtonStyle {
  let destructive: Bool
  func makeBody(configuration: Configuration) -> some View {
    RecordActionSurface(configuration: configuration, destructive: destructive)
  }
}
private struct RecordActionSurface: View {
  let configuration: ButtonStyle.Configuration
  let destructive: Bool
  @State private var hovered = false
  var body: some View {
    configuration.label.foregroundStyle(destructive ? Color.red : .primary)
      .background((destructive ? Color.red : Palette.accent).opacity(hovered ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 8))
      .opacity(configuration.isPressed ? 0.65 : 1)
      .onHover { hovered = $0 }
  }
}
