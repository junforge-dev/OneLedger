import Foundation

public enum HoldingSort {
  case value, cost, gain
  public func amount(value: Int64, cost: Int64?, gain: Int64?) -> Int64? {
    switch self { case .value: return value; case .cost: return cost; case .gain: return gain }
  }
  public static func precedes(_ left: Int64?, _ right: Int64?, descending: Bool, leftName: String, rightName: String) -> Bool {
    if left == nil && right != nil { return false }
    if right == nil && left != nil { return true }
    guard let a = left, let b = right, a != b else { return leftName < rightName }
    return descending ? a > b : a < b
  }
}
