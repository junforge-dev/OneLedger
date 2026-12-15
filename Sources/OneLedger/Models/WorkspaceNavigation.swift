import Foundation

/// Family overview is a navigation scope, never a writable book selection.
struct WorkspaceNavigation {
  var page: Page? = .overview
  private var lastBookPage: Page? = .overview
  var isFamily: Bool { page == .members }
  mutating func showFamily() {
    if !isFamily { lastBookPage = page }
    page = .members
  }
  mutating func showBook(overview: Bool = false) {
    if overview { page = .overview }
    else if isFamily { page = lastBookPage ?? .overview }
  }
}

