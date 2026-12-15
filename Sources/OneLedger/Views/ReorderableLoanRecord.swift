import LedgerCore
import SwiftUI

struct LoanRecordReorderGroup<Content: View>: View {
  let loans: [Loan]
  let move: (UUID, UUID, Bool) -> Bool
  @ViewBuilder let content: (Loan) -> Content
  @State private var drag: LoanRecordDrag?
  @State private var frames: [UUID: CGRect] = [:]
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    VStack(spacing: 10) {
      ForEach(Array(loans.enumerated()), id: \.element.id) { index, loan in
        if index > 0 { Divider() }
        ReorderableLoanRecord(loan: loan, canMoveUp: index > 0, canMoveDown: index + 1 < loans.count,
          drag: $drag, frame: frames[loan.id], finish: { location in
            guard let source = drag?.source,
                  let target = loans.first(where: { $0.id != source && frames[$0.id]?.contains(location) == true }),
                  let frame = frames[target.id] else { return }
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) {
              _ = move(source, target.id, location.y > frame.midY)
            }
          }, moveStep: { offset in
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) {
              _ = move(loan.id, loans[index + offset].id, offset > 0)
            }
          }) { content(loan) }
          .zIndex(drag?.source == loan.id ? 1 : 0)
      }
    }.onPreferenceChange(LoanRecordFrames.self) { frames = $0 }
      .onExitCommand { drag = nil }
  }
}

struct ReorderableLoanRecord<Content: View>: View {
  let loan: Loan
  let canMoveUp: Bool
  let canMoveDown: Bool
  @Binding var drag: LoanRecordDrag?
  let frame: CGRect?
  let finish: (CGPoint) -> Void
  let moveStep: (Int) -> Void
  @ViewBuilder let content: () -> Content
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @GestureState private var dragging = false
  private var isSource: Bool { drag?.source == loan.id }
  private var insertionAfter: Bool? {
    guard let drag, drag.source != loan.id, let frame, frame.contains(drag.location) else { return nil }
    return drag.location.y > frame.midY
  }

  var body: some View {
    content()
    .overlay(alignment: .topTrailing) {
      if canMoveUp || canMoveDown {
        HStack(spacing: 2) {
          Image(systemName: "line.3.horizontal")
            .font(.system(size: 16, weight: .medium)).foregroundStyle(.secondary)
            .frame(width: 36, height: 32).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 5, coordinateSpace: .global)
              .updating($dragging) { _, state, _ in state = true }
              .onChanged { value in
                drag = LoanRecordDrag(source: loan.id, location: value.location, translation: value.translation)
              }
              .onEnded { value in
                finish(value.location)
                drag = nil
              })
            .accessibilityLabel(loan.start + "借贷的拖动排序")
          Menu {
            Button("上移一条") { moveStep(-1) }.disabled(!canMoveUp)
            Button("下移一条") { moveStep(1) }.disabled(!canMoveDown)
          } label: { Image(systemName: "chevron.up.chevron.down").padding(6) }
            .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("调整记录顺序")
        }
      }
    }
    .opacity(isSource ? 0.45 : 1)
    .background(GeometryReader { proxy in
      Color.clear.preference(key: LoanRecordFrames.self, value: [loan.id: proxy.frame(in: .global)])
    })
    .background(Palette.accent.opacity(insertionAfter == nil ? 0 : 0.035), in: RoundedRectangle(cornerRadius: 12))
    .overlay(alignment: insertionAfter == true ? .bottom : .top) {
      if insertionAfter != nil {
        HStack(spacing: 0) {
          Circle().frame(width: 8, height: 8)
          Capsule().frame(height: 3)
          Circle().frame(width: 8, height: 8)
        }.foregroundStyle(Palette.accent).allowsHitTesting(false)
          .transition(.opacity).accessibilityHidden(true)
      }
    }
    .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: insertionAfter)
    .overlay(alignment: .topTrailing) {
      if isSource, let drag {
        VStack(alignment: .leading, spacing: 8) {
          Text(loan.person).font(.headline)
          Text("原本金 " + Money.format(loan.principal)).font(.body.weight(.medium))
          Text(loan.start).font(.body).foregroundStyle(.secondary)
        }.padding(18).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
          .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.accent.opacity(0.4)))
          .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
          .offset(x: drag.translation.width - 40, y: drag.translation.height)
          .allowsHitTesting(false).accessibilityHidden(true)
      }
    }
    .onChange(of: dragging) { _, active in
      if !active && isSource { drag = nil }
    }
  }
}
