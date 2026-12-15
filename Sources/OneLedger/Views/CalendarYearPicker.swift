import SwiftUI

struct CalendarYearPicker: View {
  @Binding var year: Int
  let upperBound: Int?
  @State private var presented = false
  @State private var input = ""
  private var currentYear: Int { Calendar.current.component(.year, from: Date()) }
  private var inputYear: Int? { NearbyYears.parse(input).flatMap { upperBound == nil || $0 <= upperBound! ? $0 : nil } }
  var body: some View {
    Button { input = String(year); presented = true } label: {
      HStack(spacing: 6) {
        Text(String(year) + " 年").monospacedDigit()
        Image(systemName: "chevron.down").font(.caption2)
      }
    }.buttonStyle(.plain).accessibilityLabel("选择年份 " + String(year))
      .popover(isPresented: $presented) {
        VStack(alignment: .leading, spacing: 16) {
          Text("选择年份").font(.headline)
          LazyVGrid(columns: Array(repeating: GridItem(.fixed(72)), count: 3), spacing: 8) {
            ForEach(NearbyYears.options(current: currentYear, selected: year), id: \.self) { value in
              Button { year = value; presented = false } label: {
                Text(String(value)).monospacedDigit().frame(width: 72, height: 36)
                  .background(value == year ? Palette.accent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
              }.buttonStyle(LedgerOptionButtonStyle()).disabled(upperBound.map { value > $0 } ?? false)
            }
          }
          HStack {
            TextField("其他年份", text: $input).textFieldStyle(LedgerTextFieldStyle()).onSubmit { applyInput() }
            Button("前往", action: applyInput).disabled(inputYear == nil)
          }
          if !input.isEmpty && inputYear == nil {
            Text(upperBound.map { "请输入 1–" + String($0) + " 年" } ?? "请输入有效年份")
              .font(.caption).foregroundStyle(.orange)
          }
        }.padding(16).buttonStyle(LedgerButtonStyle())
      }
  }
  private func applyInput() {
    guard let value = inputYear else { return }
    year = value; presented = false
  }
}
