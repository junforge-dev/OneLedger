import Foundation

/// A person can have several contracts and several installments in one forecast.
public struct LoanDueGroup: Identifiable {
  public let person: String
  public let items: [LoanDue]
  public var id: String { person }
  public var principal: Int64 { items.reduce(0) { $0 + $1.principal } }
  public var interest: Int64 { items.reduce(0) { $0 + $1.interest } }
  public var total: Int64 { principal + interest }
  public var loanCount: Int { Set(items.map(\.loan)).count }
  public var contracts: [LoanDueContract] {
    Dictionary(grouping: items, by: \.loan).map {
      LoanDueContract(loan: $0.key, items: $0.value.sorted { ($0.date, $0.installment) < ($1.date, $1.installment) })
    }.sorted { ($0.items.first?.date ?? "", $0.loan.uuidString) < ($1.items.first?.date ?? "", $1.loan.uuidString) }
  }
  public static func grouping(_ items: [LoanDue]) -> [LoanDueGroup] {
    Dictionary(grouping: items, by: { $0.person.trimmingCharacters(in: .whitespacesAndNewlines) }).map {
      LoanDueGroup(person: $0.key, items: $0.value.sorted { ($0.date, $0.loan.uuidString, $0.installment) < ($1.date, $1.loan.uuidString, $1.installment) })
    }.sorted { $0.person.localizedStandardCompare($1.person) == .orderedAscending }
  }
}

public struct LoanDueContract: Identifiable {
  public let loan: UUID
  public let items: [LoanDue]
  public var id: UUID { loan }
  public var total: Int64 { items.reduce(0) { $0 + $1.total } }
}
