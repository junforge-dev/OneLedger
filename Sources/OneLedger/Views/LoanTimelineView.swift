import LedgerCore
import SwiftUI

struct LoanTimelineView: View {
  let loan: Loan
  var snapshot: LoanSnapshot? = nil
  var body: some View {
    let nodes = snapshot.map { LoanTimeline.nodes(for: $0) } ?? LoanTimeline.nodes(for: loan)
    HStack(alignment: .top, spacing: 0) {
      ForEach(Array(nodes.enumerated()), id: \.element.id) { index, node in
        VStack(spacing: 4) {
          Text(node.title).font(LedgerTypography.context.weight(node.emphasized ? .semibold : .regular))
            .foregroundStyle(node.emphasized ? Palette.accent : Palette.muted)
            .lineLimit(1).minimumScaleFactor(0.85).frame(height: 18)
          ZStack {
            HStack(spacing: 0) {
              connector(visible: index > 0, dashed: node.openEnded)
              connector(visible: index < nodes.count - 1, dashed: nodes.indices.contains(index + 1) && nodes[index + 1].openEnded)
            }
            Circle().fill(Palette.surface).frame(width: 18, height: 18)
            if node.emphasized {
              Circle().fill(Palette.accent.opacity(0.14)).frame(width: 18, height: 18)
            }
            if node.openEnded {
              Circle().strokeBorder(Color.secondary.opacity(0.6), lineWidth: 1.5).frame(width: 10, height: 10)
            } else {
              Circle().fill(node.emphasized ? Palette.accent : Color.secondary.opacity(0.5))
                .frame(width: node.emphasized ? 11 : 8, height: node.emphasized ? 11 : 8)
            }
          }.frame(height: 16)
          Text(node.date ?? node.detail).font(node.emphasized ? LedgerTypography.nextDate : LedgerTypography.context)
            .foregroundStyle(node.emphasized ? Palette.accent : Palette.muted)
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.9)
            .frame(height: 21)
          Text(node.date == nil ? " " : node.detail).font(LedgerTypography.context).foregroundStyle(Palette.muted)
            .lineLimit(1).frame(height: 15)
        }.frame(maxWidth: .infinity)
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(node.title + "，" + (node.date ?? "") + "，" + node.detail)
      }
    }.frame(maxWidth: .infinity)
  }
  private func connector(visible: Bool, dashed: Bool) -> some View {
    TimelineConnector().stroke(Color.secondary.opacity(visible ? 0.25 : 0),
      style: StrokeStyle(lineWidth: 1.5, dash: dashed ? [4, 4] : []))
      .frame(maxWidth: .infinity).frame(height: 2).accessibilityHidden(true)
  }
}

private struct TimelineConnector: Shape {
  func path(in rect: CGRect) -> Path {
    Path { path in path.move(to: CGPoint(x: rect.minX, y: rect.midY)); path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
  }
}
