import Charts
import SwiftUI

/// Draws emphasis in plot coordinates without changing a mark's financial value or scale.
struct ChartHoverHighlight: View {
  let item: ChartHoverItem
  let items: [ChartHoverItem]
  let axis: ChartHoverAxis
  let innerRadius: CGFloat
  let plot: CGRect
  let proxy: ChartProxy

  var body: some View {
    Group {
      if axis == .donut {
        sector.fill(Color.white.opacity(0.2))
        sector.stroke(Color.primary.opacity(0.65), lineWidth: 2)
      } else if axis == .x, let position = proxy.position(forX: item.id) {
        let positions = items.compactMap { proxy.position(forX: $0.id) }.sorted()
        let spacing = zip(positions, positions.dropFirst()).map { $1 - $0 }.filter { $0 > 0 }.min() ?? 40
        let width = min(max(spacing * 0.65, 24), 64)
        RoundedRectangle(cornerRadius: 6).fill(Palette.accent.opacity(0.09))
          .frame(width: width, height: plot.height)
          .position(x: plot.minX + position, y: plot.midY)
        Path { path in
          path.move(to: CGPoint(x: plot.minX + position, y: plot.minY))
          path.addLine(to: CGPoint(x: plot.minX + position, y: plot.maxY))
        }.stroke(Palette.accent.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
      } else if axis == .y, let position = proxy.position(forY: item.id) {
        let positions = items.compactMap { proxy.position(forY: $0.id) }.sorted()
        let spacing = zip(positions, positions.dropFirst()).map { $1 - $0 }.filter { $0 > 0 }.min() ?? 36
        RoundedRectangle(cornerRadius: 5).fill(Palette.accent.opacity(0.1))
          .overlay(RoundedRectangle(cornerRadius: 5).stroke(Palette.accent.opacity(0.25)))
          .frame(width: plot.width, height: min(max(spacing * 0.85, 12), 42))
          .position(x: plot.midX, y: plot.minY + position)
      }
    }.allowsHitTesting(false).accessibilityHidden(true)
  }

  private var sector: Path {
    let positive = items.filter { $0.weight > 0 }
    let total = positive.reduce(0) { $0 + $1.weight }
    guard total > 0, let index = positive.firstIndex(where: { $0.id == item.id }) else { return Path() }
    let start = positive.prefix(index).reduce(0) { $0 + $1.weight } / total * 2 * .pi - .pi / 2
    let sweep = item.weight / total * 2 * .pi
    let inset = min(0.018, sweep / 4)
    let end = start + sweep - inset
    let beginning = start + inset
    let center = CGPoint(x: plot.midX, y: plot.midY)
    let radius = min(plot.width, plot.height) / 2
    let inner = radius * innerRadius
    return Path { path in
      path.move(to: CGPoint(x: center.x + cos(beginning) * radius, y: center.y + sin(beginning) * radius))
      path.addArc(center: center, radius: radius, startAngle: .radians(beginning), endAngle: .radians(end), clockwise: false)
      path.addLine(to: CGPoint(x: center.x + cos(end) * inner, y: center.y + sin(end) * inner))
      path.addArc(center: center, radius: inner, startAngle: .radians(end), endAngle: .radians(beginning), clockwise: true)
      path.closeSubpath()
    }
  }
}
