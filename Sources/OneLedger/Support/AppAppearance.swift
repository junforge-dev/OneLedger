import AppKit
import Observation
import SwiftUI

enum LedgerTheme: String, CaseIterable, Identifiable {
  case violet, ocean, jade, rose, amber
  var id: String { rawValue }
  var name: String {
    switch self {
    case .violet: return "鸢尾紫"
    case .ocean: return "海洋蓝"
    case .jade: return "松石绿"
    case .rose: return "玫瑰红"
    case .amber: return "琥珀橙"
    }
  }
  var color: Color {
    switch self {
    case .violet: return .ledgerPair(0x5544C2, 0xB8AEFF)
    case .ocean: return .ledgerPair(0x155EBA, 0x85BBFF)
    case .jade: return .ledgerPair(0x00715E, 0x6CD9BB)
    case .rose: return .ledgerPair(0xB12D54, 0xFF95AC)
    case .amber: return .ledgerPair(0xA44F0E, 0xFFB972)
    }
  }
  var solidColor: Color {
    switch self {
    case .violet: return Color(ledgerRGB: 0x5948CB)
    case .ocean: return Color(ledgerRGB: 0x1963C0)
    case .jade: return Color(ledgerRGB: 0x007761)
    case .rose: return Color(ledgerRGB: 0xB9345B)
    case .amber: return Color(ledgerRGB: 0xAF550D)
    }
  }
  var banner: [Color] {
    let end: Int
    switch self {
    case .violet: end = 0x50449E
    case .ocean: end = 0x225F9D
    case .jade: end = 0x136B63
    case .rose: end = 0x8A395F
    case .amber: end = 0x8B502D
    }
    return [Color(ledgerRGB: 0x172440), Color(ledgerRGB: end)]
  }
}

@Observable final class AppAppearance {
  static let shared = AppAppearance()
  var theme: LedgerTheme {
    didSet { defaults.set(theme.rawValue, forKey: "ledgerTheme") }
  }
  var mode: String {
    didSet {
      defaults.set(mode, forKey: "ledgerAppearance")
      applyAppearance()
    }
  }
  @ObservationIgnored private let defaults: UserDefaults
  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    theme = LedgerTheme(rawValue: defaults.string(forKey: "ledgerTheme") ?? "") ?? .violet
    let saved = defaults.string(forKey: "ledgerAppearance") ?? "system"
    mode = ["system", "light", "dark"].contains(saved) ? saved : "system"
  }
  func applyAppearance() {
    NSApp.appearance = mode == "dark" ? NSAppearance(named: .darkAqua)
      : mode == "light" ? NSAppearance(named: .aqua) : nil
  }
}
