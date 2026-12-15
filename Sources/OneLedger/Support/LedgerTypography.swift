import SwiftUI

/// Amounts and the next actionable date lead; terms and history stay quieter.
enum LedgerTypography {
  static let summaryAmount = Font.system(size: 28, weight: .semibold)
  static let recordAmount = Font.system(size: 24, weight: .semibold)
  static let groupAmount = Font.system(size: 20, weight: .semibold)
  static let name = Font.system(size: 15, weight: .semibold)
  static let nextDate = Font.system(size: 16, weight: .semibold)
  static let context = Font.system(size: 13)
}
