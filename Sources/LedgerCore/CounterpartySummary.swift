import Foundation

public struct CounterpartySummary: Identifiable {
  public var person: String
  public var loans: [Loan]
  public var date: String
  public init(person: String, loans: [Loan], date: String) {
    self.person = person; self.loans = loans; self.date = date
  }
  public var id: String { person }
  public var principal: Int64 { loans.reduce(0) { $0 + $1.principal } }
  public var remaining: Int64 { loans.reduce(0) { $0 + $1.remaining(on: date) } }
  public var interest: Int64 { loans.flatMap { $0.effectivePayments(on: date) }.reduce(0) { $0 + $1.interest } }
  public var returnedPrincipal: Int64 { loans.flatMap { $0.effectivePayments(on: date) }.reduce(0) { $0 + $1.principal } }
  public var paidTotal: Int64 { returnedPrincipal + interest }
}
extension Ledger {
  public func counterparties(owner: UUID, direction: LoanDirection, on date: String = Day.today) -> [CounterpartySummary] {
    let scoped = loans.filter { !$0.isArchived && $0.owner == owner && $0.direction == direction && $0.recognizesPrincipal(on: date) }
    return Dictionary(grouping: scoped, by: { $0.person.trimmingCharacters(in: .whitespacesAndNewlines) }).map {
      CounterpartySummary(person: $0.key, loans: $0.value, date: date)
    }.sorted { $0.person.localizedStandardCompare($1.person) == .orderedAscending }
  }
}
