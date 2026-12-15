import SwiftUI

struct LoanRecordDrag {
  let source: UUID
  var location: CGPoint
  var translation: CGSize
}

struct LoanRecordFrames: PreferenceKey {
  static var defaultValue: [UUID: CGRect] = [:]
  static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
    value.merge(nextValue(), uniquingKeysWith: { _, new in new })
  }
}
