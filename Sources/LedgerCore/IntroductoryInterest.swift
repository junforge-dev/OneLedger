import Foundation

/// An interest-only opening phase; Loan.months includes both phases and
/// Loan.method / annualRate describe the subsequent amortizing phase.
public struct IntroductoryInterest: Codable, Hashable {
  public var months: Int
  public var annualRate: Decimal
  public init(months: Int, annualRate: Decimal) {
    self.months = months; self.annualRate = annualRate
  }
}

extension Loan {
  func validateIntroductoryInterest() throws {
    guard let phase = introductoryInterest else { return }
    var rate = phase.annualRate, rounded = Decimal()
    NSDecimalRound(&rounded, &rate, 6, .plain)
    guard direction == .lent, method == .annuity || method == .principal,
      onDemand != true, creditCard == nil, fixedMonthlyInterest == nil, agreedInterest == nil,
      phase.months > 0, phase.months < months,
      rate.isFinite, rate >= 0, rate <= 100, rate == rounded else {
      throw LedgerError.invalid("先收息后分期须分别设置至少 1 期，总期数不超过 360；两段年利率为 0 至 100，最多六位小数")
    }
  }

  public var repaymentDescription: String {
    guard let phase = introductoryInterest else { return method.rawValue }
    return "前 \(phase.months) 期只收息 → 后 \(months - phase.months) 期\(method.rawValue)"
  }

  public var stagedInterestDescription: String? {
    guard let phase = introductoryInterest else { return nil }
    return "前段年利率 \(NSDecimalNumber(decimal: phase.annualRate).stringValue)% · 后段年利率 \(NSDecimalNumber(decimal: annualRate).stringValue)%"
  }

  public var firstAmortizingDate: String? {
    introductoryInterest.map { Day.addMonths(firstDue, $0.months) }
  }
}
