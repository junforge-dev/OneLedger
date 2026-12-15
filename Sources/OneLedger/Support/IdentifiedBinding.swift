import SwiftUI

extension Binding {
  /// SwiftUI can still read a retiring view during its final layout pass. Resolve by ID on
  /// every access; retain its snapshot for reads and ignore writes after the item is removed.
  func identifiedElement<Element: Identifiable>(_ snapshot: Element) -> Binding<Element>
  where Value == [Element] {
    Binding<Element>(
      get: { wrappedValue.first { $0.id == snapshot.id } ?? snapshot },
      set: { updated in
        var current = wrappedValue
        guard let index = current.firstIndex(where: { $0.id == snapshot.id }) else { return }
        current[index] = updated
        wrappedValue = current
      })
  }
}
