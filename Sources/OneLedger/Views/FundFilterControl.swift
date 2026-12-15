import LedgerCore
import SwiftUI

struct FundFilterControl: View {
  @Binding var enabled: Bool
  @Binding var minimum: Double
  @State private var input = ""
  @State private var choosing = false
  @FocusState private var focused: Bool
  var body: some View {
    HStack(spacing: 7) {
      Toggle("隐藏小于", isOn: $enabled).toggleStyle(.checkbox).fixedSize()
      HStack(spacing: 4) {
        Text("¥").foregroundStyle(.secondary)
        TextField("筛选金额", text: $input).textFieldStyle(.plain).frame(width: 57).focused($focused)
          .onChange(of: input) { _, value in
            if let cents = Money.parse(value), cents >= 0, cents <= 100_000_000_000_000 { minimum = Double(cents) / 100 }
          }
          .onChange(of: focused) { _, active in if !active { input = Money.input(Money.round(Decimal(minimum) * 100)) } }
        Button { choosing.toggle() } label: { Image(systemName: "chevron.down").font(.system(size: 11, weight: .medium)).frame(width: 20, height: 32).contentShape(Rectangle()) }
          .buttonStyle(.plain).accessibilityLabel("选择隐藏金额")
          .popover(isPresented: $choosing) {
            VStack(alignment: .leading, spacing: 4) {
              ForEach([500, 1000, 2000, 5000, 10000], id: \.self) { amount in
                Button { minimum = Double(amount); input = String(amount); choosing = false } label: {
                  HStack { Text("¥" + amount.formatted()); Spacer(); if minimum == Double(amount) { Image(systemName: "checkmark") } }
                    .padding(10).contentShape(Rectangle())
                }.buttonStyle(LedgerOptionButtonStyle())
              }
            }.padding(8).frame(width: 160)
          }
      }.padding(.horizontal, 10).frame(height: 38).ledgerInputSurface(focused: focused || choosing)
    }.font(.callout).onAppear { input = Money.input(Money.round(Decimal(minimum) * 100)) }

  }
}
