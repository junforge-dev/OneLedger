import AppKit
import LedgerCore
import SwiftUI

struct ContentView: View {
  @Bindable var store: LedgerStore
  @State private var navigation = WorkspaceNavigation()
  private var page: Page? { navigation.page }
  @State private var accountKind: AssetKind = .cash
  @State private var addingBook = false
  @State private var showingScope = false
  var body: some View {
    NavigationSplitView {
      WorkspaceSidebar(store: store, navigation: $navigation, showScope: { showingScope = true })
    } detail: {
      VStack(spacing: 0) {
        if (page ?? .overview).usesMonth { WorkspaceMonthBar(store: store, family: navigation.isFamily, showsScreenshots: page == .funds || page == .pension) }
        Group {
          switch page ?? .overview {
          case .overview:
            OverviewView(store: store,
              openAsset: { kind in
                if [.cash, .gold, .other].contains(kind) { accountKind = kind }
                navigation.page = kind == .fund ? .funds : kind == .pension ? .pension : .accounts
              })
          case .funds: AssetsView(store: store, kind: .fund)
          case .categories: CategoriesView(store: store)
          case .accounts: AccountsView(store: store, kind: $accountKind)
          case .loans: LoansView(store: store, onlyBorrowed: false)
          case .debts: DebtView(store: store)
          case .pension: PensionView(store: store)
          case .monthly: MonthlyView(store: store)
          case .members:
            OverviewView(store: store, allBooks: true, openBook: { id in
              store.selectBook(id)
              navigation.showBook(overview: true)
            })
          }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      .background(Palette.canvas)
      .id("\(store.owner?.uuidString ?? "")|\(store.currentDay)")
      .textFieldStyle(LedgerTextFieldStyle())
      .disclosureGroupStyle(LedgerDisclosureStyle())
    }
    .modifier(LedgerWindowChrome())
    .disabled(showingScope)
    .overlay {
      GeometryReader { geometry in
        if showingScope {
          ZStack(alignment: .bottomLeading) {
            Color.black.opacity(0.07).contentShape(Rectangle()).onTapGesture { showingScope = false }
            BookScopePicker(books: store.people, owner: store.owner, family: navigation.isFamily,
              selectBook: { id in store.selectBook(id); navigation.showBook() },
              showFamily: { navigation.showFamily() }, addBook: { addingBook = true },
              dismiss: { showingScope = false })
              .padding(.leading, 12).padding(.bottom, 64)
          }.frame(width: geometry.size.width, height: geometry.size.height)
        }
      }
    }
    .sheet(isPresented: $addingBook) {
      BookEditor(store: store, onCreated: { navigation.showBook(overview: true) })
    }
    .alert(
      "操作未完成",
      isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })
    ) {
      Button("知道了") { store.error = nil }
    } message: {
      Text(store.error ?? "")
    }
    .disabled(!store.ready)
  }
}
