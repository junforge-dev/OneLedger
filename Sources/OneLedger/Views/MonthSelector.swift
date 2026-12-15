import LedgerCore
import SwiftUI

struct MonthSelector: View {
  @Binding var selection: String
  let earliest: String
  @State private var presented = false
  private var years: [String] {
    let current = Int(Day.today.prefix(4)) ?? Calendar.current.component(.year, from: Date())
    return NearbyYears.options(current: current, selected: Int(selection.prefix(4)) ?? current,
      earliest: Int(earliest.prefix(4))).filter { $0 <= current }.map { String(format: "%04d", $0) }
  }
  var body: some View {
    let current = String(Day.today.prefix(7))
    HStack(spacing: 10) {
      HStack(spacing: 0) {
        step(-1).disabled(selection <= "0001-01")
        Button { presented = true } label: {
          HStack(spacing: 7) {
            Image(systemName: "calendar").foregroundStyle(Palette.accent)
            Text("\(selection.prefix(4)) 年 \(Int(selection.suffix(2)) ?? 1) 月")
              .monospacedDigit()
            Image(systemName: "chevron.down").font(.system(size: 11, weight: .medium))
          }.font(.system(size: 14, weight: .semibold))
            .padding(.horizontal, 8).frame(height: 34).contentShape(Rectangle())
        }.accessibilityLabel("选择年月 " + selection)
          .popover(isPresented: $presented, arrowEdge: .bottom) {
            YearMonthPicker(selection: selection, years: years) { value in selection = value; presented = false }
          }
        step(1).disabled(selection >= current)
      }.buttonStyle(LedgerOptionButtonStyle())
        .ledgerInputSurface(focused: presented)
      if selection != current {
        Button("回到本月") { selection = current }
          .keyboardShortcut("t", modifiers: [.command, .option])
          .buttonStyle(.plain).foregroundStyle(Palette.accent).font(LedgerTypography.context.weight(.medium))
      }
    }.fixedSize()
  }

  private func step(_ offset: Int) -> some View {
    Button {
      selection = String(Day.addMonths(selection + "-01", offset).prefix(7))
    } label: {
      Image(systemName: offset < 0 ? "chevron.left" : "chevron.right")
        .font(.system(size: 12, weight: .medium)).frame(width: 34, height: 34).contentShape(Rectangle())
    }.keyboardShortcut(offset < 0 ? .leftArrow : .rightArrow, modifiers: [.command, .option])
      .accessibilityLabel(offset < 0 ? "上个月" : "下个月")
  }
}

private struct YearMonthPicker: View {
  let selection: String
  let years: [String]
  let choose: (String) -> Void
  @State private var year: String
  @State private var yearInput = ""
  init(selection: String, years: [String], choose: @escaping (String) -> Void) {
    self.selection = selection; self.years = years; self.choose = choose
    _year = State(initialValue: String(selection.prefix(4)))
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text("选择年月").font(.headline)
      HStack {
        TextField("其他年份", text: $yearInput).textFieldStyle(LedgerTextFieldStyle()).onSubmit { applyYear() }
        Button("前往", action: applyYear).buttonStyle(LedgerButtonStyle()).disabled(validYear == nil)
      }
      HStack(alignment: .top, spacing: 18) {
        ScrollViewReader { reader in
          ScrollView {
            VStack(spacing: 4) {
              ForEach(Array(Set(years + [year])).sorted(), id: \.self) { value in
                Button { year = value } label: {
                  Text(value + " 年").font(.system(size: 14).weight(year == value ? .semibold : .regular))
                    .frame(width: 90, height: 34)
                    .background(year == value ? Palette.accent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
                    .foregroundStyle(year == value ? Palette.accent : .primary)
                }.buttonStyle(LedgerOptionButtonStyle()).id(value)
              }
            }
          }.frame(width: 104, height: 198)
            .onAppear { reader.scrollTo(year, anchor: .center) }
            .onChange(of: year) { _, value in reader.scrollTo(value, anchor: .center) }
        }
        Divider().frame(height: 198)
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(58)), count: 3), spacing: 12) {
          ForEach(1...12, id: \.self) { month in
            let value = String(format: "%@-%02d", year, month)
            Button { choose(value) } label: {
              Text("\(month) 月").font(.system(size: 14, weight: .medium)).frame(width: 58, height: 38)
                .background(value == selection ? Palette.buttonAccent : Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                .foregroundStyle(value == selection ? Color.white : .primary)
            }.buttonStyle(LedgerOptionButtonStyle()).disabled(value > String(Day.today.prefix(7)))
              .accessibilityLabel(value)
          }
        }
      }
    }.padding(20)
  }
  private var validYear: Int? {
    guard let year = NearbyYears.parse(yearInput), year <= (Int(Day.today.prefix(4)) ?? 0) else { return nil }
    return year
  }
  private func applyYear() {
    guard let value = validYear else { return }
    year = String(format: "%04d", value)
  }
}
