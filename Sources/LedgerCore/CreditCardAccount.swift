import Foundation

/// An uninstalmented credit card balance uses monthly debt valuations.
/// Billing days are optional reference information, not automatic repayment instructions.
public struct CreditCardAccount: Codable, Hashable {
  public var statementDay: Int?
  public var repaymentDay: Int?
  public init(statementDay: Int? = nil, repaymentDay: Int? = nil) {
    self.statementDay = statementDay; self.repaymentDay = repaymentDay
  }
  public func validate() throws {
    guard statementDay.map({ (1...31).contains($0) }) ?? true,
          repaymentDay.map({ (1...31).contains($0) }) ?? true else {
      throw LedgerError.invalid("出账日和还款日请填写 1 至 31 日，或留空")
    }
  }
}
