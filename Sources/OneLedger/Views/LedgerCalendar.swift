import LedgerCore
import SwiftUI

struct LedgerCalendar: View {
  @Binding var selection: Date
  let upperBound: Date?
  let title: String
  let onSelect: () -> Void
  private enum Mode { case days, months, years }
  @State private var mode: Mode = .days
  @State private var displayed = Date()
  @State private var input = ""
  @State private var issue = ""
  @FocusState private var inputFocused: Bool
  private let calendar = Calendar.current
  private var year: Int { calendar.component(.year, from: displayed) }
  private var month: Int { calendar.component(.month, from: displayed) }
  private var start: Date { calendar.dateInterval(of: .month, for: displayed)!.start }
  private var offset: Int { (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7 }
  private var days: Int { calendar.range(of: .day, in: .month, for: displayed)!.count }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(title).font(.headline)
      HStack(spacing: 8) {
        TextField("YYYY-MM-DD", text: $input).textFieldStyle(LedgerTextFieldStyle())
          .focused($inputFocused)
          .accessibilityLabel("直接输入日期").onSubmit(applyInput)
          .onChange(of: input) { _, _ in issue = "" }
        Button("确定", action: applyInput)
      }
      if !issue.isEmpty { Text(issue).font(.caption).foregroundStyle(.orange) }
      header
      Group {
        switch mode {
        case .days: dayGrid
        case .months: monthGrid
        case .years: yearGrid
        }
      }.frame(minHeight: 246, alignment: .top)
      Divider()
      HStack {
        Button("今天") { choose(min(Date(), upperBound ?? Date())) }
        Button("月初") { choose(start) }.disabled(!allowed(start))
        Spacer()
        Text("点选日期即可完成").font(.caption).foregroundStyle(.secondary)
      }
    }.padding(18).frame(width: 340).background(.background)
      .buttonStyle(LedgerButtonStyle())
      .onAppear { displayed = selection; input = selection.ledgerDay; inputFocused = true }
  }
  private var header: some View {
    HStack(spacing: 6) {
      Button {
        if mode == .days { move(-1) } else { mode = .days }
      } label: { Image(systemName: "chevron.left").frame(width: 16, height: 18) }
        .accessibilityLabel(mode == .days ? "上个月" : "返回日期")
        .disabled(mode == .days && !canMove(-1))
      Spacer(minLength: 4)
      Button { mode = mode == .years ? .days : .years } label: {
        HStack(spacing: 5) { Text(String(year) + " 年"); Image(systemName: "chevron.down").font(.caption2) }
          .frame(minHeight: 36)
      }.buttonStyle(.plain).accessibilityLabel("选择年份 " + String(year))
      Button { mode = mode == .months ? .days : .months } label: {
        HStack(spacing: 5) { Text(String(month) + " 月"); Image(systemName: "chevron.down").font(.caption2) }
          .frame(minHeight: 36)
      }.buttonStyle(.plain).accessibilityLabel("选择月份 " + String(month)).foregroundStyle(Palette.accent)
      Spacer(minLength: 4)
      if mode == .days {
        Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 16, height: 18) }
          .accessibilityLabel("下个月").disabled(!canMove(1))
      } else { Color.clear.frame(width: 36, height: 36) }
    }.font(.system(size: 14, weight: .medium))
  }
  private var dayGrid: some View {
    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 7), spacing: 4) {
      ForEach(0..<7, id: \.self) { i in
        Text(calendar.veryShortStandaloneWeekdaySymbols[(calendar.firstWeekday - 1 + i) % 7])
          .font(.system(size: 12)).foregroundStyle(.secondary).frame(height: 24)
      }
      ForEach(0..<(offset + days), id: \.self) { index in
        if index < offset { Color.clear.frame(height: 36) }
        else {
          let day = calendar.date(byAdding: .day, value: index - offset, to: start)!
          let selected = calendar.isDate(day, inSameDayAs: selection)
          Button { choose(day) } label: {
            Text(String(index - offset + 1)).font(.system(size: 14, weight: selected ? .semibold : .regular))
              .frame(maxWidth: .infinity).frame(height: 36)
              .foregroundStyle(selected ? Color.white : Color.primary)
              .background(selected ? Palette.accent : calendar.isDateInToday(day) ? Palette.accent.opacity(0.08) : .clear,
                in: RoundedRectangle(cornerRadius: 8))
              .contentShape(Rectangle())
          }.buttonStyle(LedgerOptionButtonStyle()).disabled(!allowed(day))
            .accessibilityLabel(day.formatted(.dateTime.year().month().day()))
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
      }
    }
  }
  private var monthGrid: some View {
    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 10) {
      ForEach(1...12, id: \.self) { value in
        option(String(value) + " 月", selected: value == month) {
          displayed = date(year: year, month: value); mode = .days
        }.disabled(!allowed(date(year: year, month: value)))
      }
    }
  }
  private var yearGrid: some View {
    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 10) {
      ForEach(NearbyYears.options(current: calendar.component(.year, from: Date()), selected: year), id: \.self) { value in
        option(String(value), selected: value == year) {
          let upperMonth = upperBound.flatMap { calendar.component(.year, from: $0) == value ? calendar.component(.month, from: $0) : nil }
          displayed = date(year: value, month: min(month, upperMonth ?? 12)); mode = .months
        }.disabled(upperBound.map { value > calendar.component(.year, from: $0) } ?? false)
      }
    }
  }
  private func option(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title).monospacedDigit().frame(maxWidth: .infinity).frame(height: 40)
        .foregroundStyle(selected ? Palette.accent : .primary)
        .background(selected ? Palette.accent.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
    }.buttonStyle(LedgerOptionButtonStyle())
  }
  private func date(year: Int, month: Int) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: 1)) ?? start
  }
  private func allowed(_ day: Date) -> Bool { upperBound.map { day.ledgerDay <= $0.ledgerDay } ?? true }
  private func canMove(_ months: Int) -> Bool {
    guard let value = calendar.date(byAdding: .month, value: months, to: start),
      (1...9999).contains(calendar.component(.year, from: value)) else { return false }
    return allowed(value)
  }
  private func move(_ months: Int) {
    if canMove(months) { displayed = calendar.date(byAdding: .month, value: months, to: start)! }
  }
  private func choose(_ day: Date) {
    guard allowed(day) else { return }
    selection = day; onSelect()
  }
  private func applyInput() {
    guard let day = CalendarDateInput.parse(input, upperBound: upperBound) else {
      issue = upperBound.map { "请输入有效日期，不晚于 " + $0.ledgerDay } ?? "请输入有效日期，如 2026-10-04"
      return
    }
    choose(day)
  }
}
