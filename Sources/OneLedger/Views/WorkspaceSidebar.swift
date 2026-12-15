import AppKit
import SwiftUI

struct WorkspaceSidebar: View {
  let store: LedgerStore
  @Binding var navigation: WorkspaceNavigation
  let showScope: () -> Void
  @FocusState private var focused: Page?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Namespace private var highlight
  private let sections: [(title: String, pages: [Page])] = [
    ("概览", [.overview, .monthly]), ("资产", [.funds, .pension, .accounts]), ("往来", [.loans, .debts])
  ]
  private var pages: [Page] { sections.flatMap { $0.pages } }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 10) {
        Image(nsImage: NSApplication.shared.applicationIconImage).resizable().frame(
          width: 30, height: 30)
        Text("OneLedger").font(.system(size: 18, weight: .semibold)).foregroundStyle(Palette.ink)
        Spacer(minLength: 0)
      }.frame(height: 32).padding(.horizontal, 18).padding(.top, 16)
        .modifier(LedgerWindowDrag())
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          if navigation.isFamily {
            section("家庭", [.members])
          } else {
            ForEach(sections, id: \.title) { group in section(group.title, group.pages) }
          }
        }.padding(.horizontal, 12).padding(.vertical, 12)
          .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: navigation.page)
      }.scrollBounceBehavior(.basedOnSize)
      if navigation.isFamily {
        Button { navigation.showBook() } label: {
          Label("返回“" + store.scopeName + "”", systemImage: "arrow.uturn.backward")
            .frame(maxWidth: .infinity, alignment: .leading)
        }.buttonStyle(LedgerButtonStyle()).padding(.horizontal, 12)
      }
      Rectangle().fill(Palette.border).frame(height: 1).padding(.horizontal, 16)
      HStack(spacing: 6) {
        BookScopeButton(name: store.scopeName, family: navigation.isFamily) { showScope() }
        SettingsLink {
          Image(systemName: "gearshape").font(.system(size: 17))
            .frame(width: 40, height: 40).contentShape(Rectangle())
        }.buttonStyle(LedgerOptionButtonStyle()).foregroundStyle(Palette.muted).accessibilityLabel("设置")
      }.padding(.horizontal, 12).padding(.bottom, 12)

    }.navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
  }
  private func section(_ title: String, _ items: [Page]) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.muted)
        .padding(.horizontal, 12).padding(.bottom, 2).accessibilityAddTraits(.isHeader)
      ForEach(items) { page in
        let selected = (navigation.page ?? .overview) == page
        Button { navigation.page = page } label: {
          HStack(spacing: 11) {
            Image(systemName: page.icon).font(.system(size: 15, weight: .medium))
              .frame(width: 20).foregroundStyle(selected ? Palette.accent : Palette.muted)
            Text(page.rawValue).font(.system(size: 14, weight: selected ? .semibold : .regular))
              .foregroundStyle(selected ? Palette.accent : Palette.ink)
          }.padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 39, alignment: .leading)
            .background {
              if selected {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                  .fill(Palette.accent.opacity(0.13)).matchedGeometryEffect(id: "page", in: highlight)
              }
            }.contentShape(Rectangle())
        }.buttonStyle(LedgerOptionButtonStyle())
          .accessibilityAddTraits(selected ? .isSelected : [])
          .keyboardShortcut(shortcut(for: page))
          .focused($focused, equals: page)
          .onMoveCommand { direction in
            guard let index = pages.firstIndex(of: page), direction == .up || direction == .down else { return }
            let next = index + (direction == .down ? 1 : -1)
            guard pages.indices.contains(next) else { return }
            navigation.page = pages[next]
            focused = pages[next]
          }
      }
    }
  }

  private func shortcut(for page: Page) -> KeyboardShortcut? {
    guard let index = pages.firstIndex(of: page) else { return nil }
    return KeyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
  }
}
