import SwiftUI

struct CounterpartyPicker: View {
  let names: [String]
  let selected: String
  let select: (String) -> Void
  let dismiss: () -> Void
  @State private var search = ""
  private var matches: [String] {
    let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
    return names.filter { query.isEmpty || $0.localizedCaseInsensitiveContains(query) }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("选择已有联系人").font(.system(size: 18, weight: .semibold))
        Spacer()
        Button(action: dismiss) { Image(systemName: "xmark").frame(width: 28, height: 28) }
          .buttonStyle(.plain).accessibilityLabel("关闭联系人选择")
      }
      LedgerSearchField(text: $search, placeholder: "搜索姓名或机构").font(.system(size: 16))
      ScrollView {
        LazyVStack(spacing: 6) {
          ForEach(matches, id: \.self) { name in
            Button { select(name) } label: {
              HStack(spacing: 12) {
                Image(systemName: "person.crop.circle").foregroundStyle(.secondary)
                Text(name).font(.system(size: 18, weight: name == selected ? .semibold : .regular))
                  .lineLimit(2).multilineTextAlignment(.leading)
                Spacer()
                if name == selected { Image(systemName: "checkmark").foregroundStyle(Palette.accent) }
              }.padding(.horizontal, 12).frame(minHeight: 50).frame(maxWidth: .infinity, alignment: .leading)
                .background(name == selected ? Palette.accent.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
            }.buttonStyle(LedgerOptionButtonStyle())
              .accessibilityAddTraits(name == selected ? .isSelected : [])
          }
          if matches.isEmpty { Text("没有匹配的联系人").font(.callout).foregroundStyle(.secondary).padding() }
        }
      }.frame(height: min(330, max(70, CGFloat(matches.count) * 56)))
    }.padding(20).frame(width: 350).onExitCommand(perform: dismiss)
  }
}
