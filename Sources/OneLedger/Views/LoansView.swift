import LedgerCore
import SwiftUI

struct LoansView: View {
  let store: LedgerStore
  let onlyBorrowed: Bool
  var personalOnly = false
  var debtSelection: Binding<Int>? = nil
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var adding = false
  @State private var addingPerson = ""
  @State private var historyPerson: PersonalBorrower?
  @State private var monthlyPerson: PersonalBorrower?
  @State private var showingLegacy = false
  @State private var filter: LoanRecordStatus = .active
  @State private var details: Loan?
  @State private var search = ""
  @State private var collapsedPeople: Set<String> = []
  /// Category scope is independent of the UI search and record-state filter.
  var rows: [Loan] {
    store.loans.filter { loan in
      loan.direction == (onlyBorrowed ? .borrowed : .lent)
        && (!onlyBorrowed || loan.isPersonalBorrowing == personalOnly)
    }
  }

  var personSnapshots: [LoanSnapshot] { rows.map { store.loanSnapshot($0) } }

  var body: some View {
    let categorySnapshots = personSnapshots
    let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
    let snapshots = query.isEmpty ? categorySnapshots : categorySnapshots.filter {
      $0.loan.person.localizedCaseInsensitiveContains(query)
    }
    let scoped = snapshots.map(\.loan)
    let statuses = LoanRecordStatus.allCases.filter { status in
      status != .overdue || filter == status || categorySnapshots.contains { LoanRecordStatus($0) == status }
    }
    let visible = snapshots.filter { LoanRecordStatus($0) == filter }.map(\.loan)
    let groups = recordGroups(visible)
    let history = Dictionary(grouping: snapshots, by: { $0.loan.person.trimmingCharacters(in: .whitespacesAndNewlines) })
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 20) {
        HStack(spacing: 16) {
          PageTitle(title: onlyBorrowed ? "借入与负债" : "借出管理")
          if !categorySnapshots.isEmpty || !search.isEmpty {
            LedgerSearchField(text: $search, placeholder: "搜索姓名或机构").frame(width: 220)
          }
          Button(onlyBorrowed ? (personalOnly ? "新增个人借入" : "新增贷款") : "新增借出", systemImage: "plus") { addingPerson = ""; adding = true }
            .buttonStyle(LedgerButtonStyle(prominent: true))
        }
        if let debtSelection {
          DebtSections(selection: debtSelection)
        }
        if categorySnapshots.isEmpty {
          EmptyCard(title: onlyBorrowed ? (personalOnly ? "记录第一笔个人借入" : "记录第一笔贷款") : "记录第一笔借出",
            detail: "填写往来对象、本金和还款方式，即可查看日期与应收付金额。", icon: "arrow.left.arrow.right")
        } else {
          if store.owner != nil {
            LoanForecastView(store: store, snapshots: snapshots, wording: LoanWording(search: search, loans: scoped, category: onlyBorrowed ? (personalOnly ? "个人借入" : "贷款") : nil),
              forecast: LoanForecast(snapshots: snapshots, direction: onlyBorrowed ? .borrowed : .lent, on: store.currentDay), borrowed: onlyBorrowed)
          }
          HStack {
            Text(onlyBorrowed ? (personalOnly ? "个人借入记录" : "贷款记录") : "借出记录").font(LedgerTypography.name)
            Text("\(groups.count) 人 · \(groups.reduce(0) { $0 + $1.loans.count }) 笔").font(LedgerTypography.context).foregroundStyle(.secondary)
            Spacer()
            if groups.count > 1 {
              let names = Set(groups.map(\.person))
              let allCollapsed = names.isSubset(of: collapsedPeople)
              Button(allCollapsed ? "全部展开" : "全部收起") {
                if allCollapsed { collapsedPeople.subtract(names) }
                else { collapsedPeople.formUnion(names) }
              }.buttonStyle(.plain).foregroundStyle(Palette.accent).fixedSize()
            }
            LedgerSegments(title: "记录状态", selection: $filter,
              options: statuses.map { ($0, $0.rawValue) })
              .frame(width: CGFloat(statuses.count) * 80)
              .onChange(of: filter) { _, _ in collapsedPeople.removeAll() }
          }
          if visible.isEmpty {
            EmptyCard(title: query.isEmpty ? "暂无\(filter.rawValue)记录" : "没有匹配的\(filter.rawValue)记录",
              detail: query.isEmpty ? "切换记录状态可查看其他借款。" : "请更换关键词或切换记录状态。")
          }
          ForEach(groups) { group in
            VStack(alignment: .leading, spacing: 10) {
              let expanded = !collapsedPeople.contains(group.person)
              let personRows = history[group.person] ?? []
              let totals = LoanPersonTotals(snapshots: personRows, status: filter)
              LoanPersonHeader(person: group.person, totals: totals, borrowed: onlyBorrowed,
                status: filter,
                expanded: expanded) {
                  if expanded { collapsedPeople.insert(group.person) }
                  else { collapsedPeople.remove(group.person) }
                }
              if totals.archivedCount < totals.count {
                HStack {
                  Button(onlyBorrowed ? "每月应还" : "每月应收", systemImage: "calendar") { monthlyPerson = PersonalBorrower(name: group.person) }
                  if personalOnly {
                    Button("往来明细") { historyPerson = PersonalBorrower(name: group.person) }
                    Button("追加借入", systemImage: "plus") { addingPerson = group.person; adding = true }
                  }
                  Spacer()
                }.buttonStyle(.plain).foregroundStyle(Palette.accent).font(.body.weight(.medium)).padding(.horizontal, 10).frame(minHeight: 30)
              }
              if expanded {
                Divider()
                LoanRecordReorderGroup(loans: group.loans, move: { source, target, after in
                  store.update { try $0.moveLoan(source, relativeTo: target, after: after) }
                }) { loan in
                  LoanRecordView(snapshot: store.loanSnapshot(loan), summarizedByPerson: totals.count - totals.archivedCount == 1,
                    showDetails: { details = loan })
                }
              }
            }.padding(12).ledgerCard()
              .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: group.loans.map(\.id))
          }
        }
        if personalOnly && store.assets.contains(where: { $0.kind == .debt && $0.creditCardAccount == nil }) {
          Button("查看历史负债余额") { showingLegacy = true }
            .font(.callout).buttonStyle(.plain).foregroundStyle(.secondary)
        }
      }.padding(24)
    }.sheet(isPresented: $adding) { LoanEditor(store: store, direction: onlyBorrowed ? .borrowed : .lent, personalBorrowing: personalOnly, person: addingPerson) }
      .sheet(item: $monthlyPerson) { person in
        LoanMonthlyHistoryView(person: person.name,
          snapshots: history[person.name] ?? [], borrowed: onlyBorrowed, on: store.currentDay,
          category: onlyBorrowed ? (personalOnly ? "个人借入" : "贷款") : "借出")
      }
      .sheet(item: $historyPerson) { PersonalBorrowingHistory(store: store, person: $0.name) }
      .sheet(isPresented: $showingLegacy) { LegacyDebtRecordsSheet(store: store) }
      .sheet(item: $details) { LoanDetailView(store: store, original: $0) }

  }
  private func recordGroups(_ loans: [Loan]) -> [CounterpartySummary] {
    Dictionary(grouping: loans, by: { $0.person.trimmingCharacters(in: .whitespacesAndNewlines) }).map {
      CounterpartySummary(person: $0.key, loans: LoanRecordOrder.sorted($0.value), date: Day.today)
    }.sorted {
      $0.person.localizedStandardCompare($1.person) == .orderedAscending
    }
  }
}

struct DebtView: View {
  let store: LedgerStore
  @State private var mode = 0
  var body: some View {
    if mode == 2 { AssetsView(store: store, kind: .debt, debtSelection: $mode, creditCardsOnly: true) }
    else { LoansView(store: store, onlyBorrowed: true, personalOnly: mode == 1, debtSelection: $mode).id(mode) }
  }
}

struct DebtSections: View {
  @Binding var selection: Int
  var body: some View {
    LedgerSegments(title: "负债类型", selection: $selection,
      options: [(0, "贷款"), (2, "信用卡"), (1, "个人借入")]).frame(width: 400)
  }
}
