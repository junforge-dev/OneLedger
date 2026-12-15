import LedgerCore
import SwiftUI

struct BookScopeButton: View {
  let name: String
  let family: Bool
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      HStack(spacing: 10) {
        Image(systemName: family ? "square.stack.3d.up.fill" : "book.closed.fill")
          .font(.system(size: 16)).foregroundStyle(Palette.accent).frame(width: 20)
        Text(family ? "家庭总览" : name).font(.system(size: 14, weight: .medium))
          .foregroundStyle(Palette.ink).lineLimit(1).truncationMode(.middle)
        Spacer(minLength: 2)
        Image(systemName: "chevron.up").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.muted)
      }.padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
        .background(Palette.surface.opacity(0.78), in: RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
    }.buttonStyle(LedgerOptionButtonStyle()).keyboardShortcut("b", modifiers: [.option, .command]).accessibilityLabel("切换账本或家庭总览，当前\(family ? "家庭总览" : name)")
  }
}

struct BookScopePicker: View {
  let books: [Person]
  let owner: UUID?
  let family: Bool
  let selectBook: (UUID) -> Void
  let showFamily: () -> Void
  let addBook: () -> Void
  let dismiss: () -> Void
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text("选择账本").font(.system(size: 15, weight: .semibold))
        Spacer()
        Button(action: dismiss) { Image(systemName: "xmark").font(.caption) }
          .buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("关闭账本切换")
      }.padding(.horizontal, 10).padding(.vertical, 8)
      option("家庭总览", subtitle: "", icon: "square.stack.3d.up", selected: family) {
        showFamily()
      }
      Divider().padding(.vertical, 4)
      ScrollView {
        VStack(spacing: 4) {
          ForEach(books) { book in
            option(book.name, subtitle: "", icon: "book.closed", selected: !family && book.id == owner) {
              selectBook(book.id)
            }
          }
        }
      }.frame(height: min(CGFloat(books.count) * 48, 240))
      Divider().padding(.vertical, 4)
      option("添加账本…", subtitle: "", icon: "plus", selected: false, action: addBook)
    }.padding(12).frame(width: 292)
      .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
      .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.primary.opacity(0.1)))
      .shadow(color: .black.opacity(0.14), radius: 24, y: 8)
      .onExitCommand(perform: dismiss)
  }
  private func option(_ title: String, subtitle: String, icon: String, selected: Bool, action: @escaping () -> Void) -> some View {
    Button { dismiss(); action() } label: {
      HStack(spacing: 10) {
        Image(systemName: icon).frame(width: 20).foregroundStyle(Palette.accent)
        VStack(alignment: .leading, spacing: 4) {
          Text(title).font(.system(size: 15, weight: selected ? .semibold : .regular))
          if !subtitle.isEmpty { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
        }
        Spacer()
        if selected { Image(systemName: "checkmark").foregroundStyle(Palette.accent) }
      }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(selected ? Palette.accent.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
    }.buttonStyle(LedgerOptionButtonStyle()).accessibilityAddTraits(selected ? .isSelected : [])
  }
}
