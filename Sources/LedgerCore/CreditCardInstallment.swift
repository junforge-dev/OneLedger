import Foundation

public struct CreditCardInstallment: Codable, Hashable {
  public var totalFee: Int64
  public var feeUpfront: Bool
  public init(totalFee: Int64, feeUpfront: Bool = false) {
    self.totalFee = totalFee; self.feeUpfront = feeUpfront
  }
  public func schedule(principal: Int64, months: Int, firstDue: String) -> [Installment] {
    guard (1...360).contains(months) else { return [] }
    let principalPart = principal / Int64(months)
    let feePart = totalFee / Int64(months)
    return (1...months).map { i in
      let p = i == months ? principal - principalPart * Int64(months - 1) : principalPart
      let fee = feeUpfront ? (i == 1 ? totalFee : 0) : (i == months ? totalFee - feePart * Int64(months - 1) : feePart)
      return Installment(number: i, date: Day.addMonths(firstDue, i - 1), principal: p, interest: fee)
    }
  }
}
