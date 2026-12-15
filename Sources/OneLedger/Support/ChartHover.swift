import Charts
import LedgerCore
import SwiftUI

struct ChartHoverItem: Identifiable {
  var id: String
  var lines: [(String, Int64?)]
  var weight: Double = 0
  init(_ id: String, _ lines: [(String, Int64?)], weight: Double = 0) {
    self.id = id; self.lines = lines; self.weight = weight
  }
}
enum ChartHoverAxis { case x, y, donut }

private struct ChartHoverModifier: ViewModifier {
  let items: [ChartHoverItem]
  let axis: ChartHoverAxis
  let innerRadius: CGFloat
  @State private var selected: String?
  @State private var cursor = CGPoint.zero
  func body(content: Content) -> some View {
    content.chartOverlay { proxy in
      GeometryReader { geometry in
        if let anchor = proxy.plotFrame {
          let plot = geometry[anchor]
          ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle()).onContinuousHover { phase in
              switch phase {
              case .ended: selected = nil
              case .active(let location):
                cursor = location
                selected = selection(at: location, plot: plot, proxy: proxy)
              }
            }
            if let item = items.first(where: { $0.id == selected }) {
              ChartHoverHighlight(item: item, items: items, axis: axis, innerRadius: innerRadius, plot: plot, proxy: proxy)
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipShape(ChartPlotClip(rect: plot))
              let height = CGFloat(42 + item.lines.count * 23)
              VStack(alignment: .leading, spacing: 9) {
                Text(item.id).font(.system(size: 12, weight: .semibold))
                ForEach(item.lines.indices, id: \.self) { index in
                  HStack(spacing: 14) {
                    Text(item.lines[index].0).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Text(item.lines[index].1.map(Money.format) ?? "待补充").monospacedDigit()
                  }.font(.system(size: 11))
                }
              }.padding(12).frame(width: 218)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.12)))
                .shadow(color: .black.opacity(0.1), radius: 8, y: 3)
                .position(x: min(max(cursor.x + 122, 117), max(117, geometry.size.width - 117)),
                          y: min(max(cursor.y - height / 2 - 14, height / 2 + 5), max(height / 2 + 5, geometry.size.height - height / 2 - 5)))
                .allowsHitTesting(false).accessibilityIdentifier("chart-value-tooltip")
            }
          }
        }
      }
    }.onChange(of: items.map(\.id)) { _, _ in selected = nil }
  }
  private func selection(at point: CGPoint, plot: CGRect, proxy: ChartProxy) -> String? {
    guard plot.contains(point) else { return nil }
    if axis == .donut {
      let dx = point.x - plot.midX, dy = point.y - plot.midY
      let radius = min(plot.width, plot.height) / 2
      let distance = hypot(dx, dy)
      guard distance <= radius, distance >= radius * innerRadius else { return nil }
      var angle = atan2(dx, -dy)
      if angle < 0 { angle += 2 * .pi }
      let positive = items.filter { $0.weight > 0 }
      let target = angle / (2 * .pi) * positive.reduce(0) { $0 + $1.weight }
      var sum = 0.0
      for item in positive { sum += item.weight; if target < sum { return item.id } }
      return nil
    }
    return items.compactMap { item -> (String, CGFloat)? in
      let position = axis == .x ? proxy.position(forX: item.id) : proxy.position(forY: item.id)
      guard let position else { return nil }
      let coordinate = axis == .x ? point.x - plot.minX : point.y - plot.minY
      return (item.id, abs(position - coordinate))
    }.min { $0.1 < $1.1 }?.0
  }
}
extension View {
  func ledgerHover(_ items: [ChartHoverItem], axis: ChartHoverAxis = .x, innerRadius: CGFloat = 0.65) -> some View {
    modifier(ChartHoverModifier(items: items, axis: axis, innerRadius: innerRadius))
  }
}

private struct ChartPlotClip: Shape {
  let rect: CGRect
  func path(in bounds: CGRect) -> Path { Path(rect) }
}
