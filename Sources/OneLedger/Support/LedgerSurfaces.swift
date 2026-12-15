import SwiftUI

extension Color {
  init(ledgerRGB rgb: Int) {
    self.init(.sRGB, red: Double(rgb >> 16 & 255) / 255,
      green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
  }

  static func ledgerPair(_ light: Int, _ dark: Int) -> Color {
    let day = NSColor(Color(ledgerRGB: light))
    let night = NSColor(Color(ledgerRGB: dark))
    return Color(nsColor: NSColor(name: nil) { appearance in
      appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? night : day
    })
  }
}

extension Palette {
  static let canvas = Color.ledgerPair(0xF3F5FA, 0x11141C)
  static let surface = Color.ledgerPair(0xFFFFFF, 0x1D222E)
  static let control = Color.ledgerPair(0xFFFFFF, 0x292F3E)
  static let track = Color.ledgerPair(0xE7EAF2, 0x151923)
  static let ink = Color.ledgerPair(0x192338, 0xF0F3FB)
  static let muted = Color.ledgerPair(0x5A6880, 0xADB9CD)
  static let border = Color.ledgerPair(0x223557, 0xD3DEFA).opacity(0.10)
  static let shadow = Color.ledgerPair(0x23365E, 0x000000).opacity(0.07)
}

/// A quiet engraved pattern, confined to the balance banner and its settings preview.
struct BalanceBackdrop: View {
  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
    let colors = AppAppearance.shared.theme.banner
    LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
      .overlay {
        Canvas { context, size in
          let w = size.width, h = size.height
          var lines = Path()
          for i in 0...26 {
            let phase = CGFloat(i) / 26
            lines.move(to: CGPoint(x: w * (0.19 + phase * 0.24), y: h * 1.15))
            lines.addCurve(to: CGPoint(x: w * 1.04, y: h * (0.78 - phase * 1.24)),
              control1: CGPoint(x: w * 0.57, y: -h * (0.95 - phase * 1.5)),
              control2: CGPoint(x: w * 0.61, y: h * (2.45 - phase * 0.55)))
          }
          context.stroke(lines, with: .color(.white.opacity(0.12)), lineWidth: 0.65)
        }.allowsHitTesting(false)
      }.clipShape(shape)
      .overlay(shape.strokeBorder(.white.opacity(0.12)))
      .shadow(color: colors[0].opacity(0.14), radius: 8, y: 4)
      .accessibilityHidden(true)
  }
}

struct LedgerGlyph: View {
  let symbol: String
  let tint: Color
  var body: some View {
    Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
      .foregroundStyle(tint).frame(width: 26, height: 26)
      .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
      .accessibilityHidden(true)
  }
}

struct LedgerChevron: View {
  let expanded: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var body: some View {
    Image(systemName: "chevron.right")
      .font(.system(size: 12, weight: .semibold))
      .foregroundStyle(expanded ? Palette.accent : Palette.muted)
      .rotationEffect(.degrees(expanded ? 90 : 0))
      .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: expanded)
      .accessibilityHidden(true)
  }
}

struct LedgerTileStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    TileFeedback(configuration: configuration)
  }

  private struct TileFeedback: View {
    let configuration: ButtonStyle.Configuration
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
      configuration.label
        .overlay {
          RoundedRectangle(cornerRadius: 15, style: .continuous)
            .strokeBorder(Palette.accent.opacity(hovered ? 0.42 : 0))
            .allowsHitTesting(false)
        }
        .scaleEffect(!reduceMotion && configuration.isPressed ? 0.99 : 1)
        .offset(y: !reduceMotion && hovered && !configuration.isPressed ? -1 : 0)
        .opacity(configuration.isPressed ? 0.85 : 1)
        .animation(.easeOut(duration: 0.12), value: hovered)
        .animation(.easeOut(duration: 0.10), value: configuration.isPressed)
        .onHover { hovered = $0 }
    }
  }
}

extension View {
  func ledgerInputSurface(focused: Bool) -> some View {
    let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
    return background(Palette.control, in: shape)
      .overlay(shape.strokeBorder(focused ? Palette.accent : Palette.border, lineWidth: focused ? 1.5 : 1))
      .background(shape.stroke(Palette.accent.opacity(focused ? 0.13 : 0), lineWidth: 5))
      .animation(.easeOut(duration: 0.12), value: focused)
  }

  func ledgerCard(tint: Color? = nil) -> some View {
    let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
    return frame(maxWidth: .infinity, alignment: .leading)
      .background {
        shape.fill(Palette.surface)
          .shadow(color: Palette.shadow, radius: 5, y: 2)
        if let tint {
          shape.fill(LinearGradient(colors: [tint.opacity(0.09), tint.opacity(0.018)],
            startPoint: .topLeading, endPoint: .bottomTrailing))
        }
      }
      .overlay(shape.strokeBorder(tint?.opacity(0.18) ?? Palette.border, lineWidth: 0.8).allowsHitTesting(false))
  }
}
