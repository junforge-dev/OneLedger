import Foundation
import LedgerCore
// After `swift test`, run with:
// swiftc -I .build/debug -L .build/debug -lLedgerCore script/benchmark_loans.swift -o /tmp/oneledger-benchmark
// /tmp/oneledger-benchmark
// Synthetic data only; this never opens or modifies a ledger database.
let owner = UUID()
var ledger = Ledger()
ledger.loans = (0..<20).map { index in
  Loan(owner: owner, person: "测试对象\(index % 5)", direction: .lent, principal: 5000000,
    annualRate: 6, months: 120, method: .annuity, start: "2024-01-01", firstDue: "2024-02-01")
}
let date = "2026-10-03"
var checksum: Int64 = 0
func measure(_ name: String, _ work: () -> Void) {
  let start = Date()
  work()
  print("\(name): \(String(format: "%.2f", Date().timeIntervalSince(start) * 1000)) ms")
}
measure("20 loans × 120 installments, forecast and balances") {
  checksum += ledger.loanForecast(owner: owner, direction: .lent, on: date).current.total
  for loan in ledger.loans {
    checksum += loan.balanceDue(on: date).principal
    checksum += loan.pendingInstallments(on: date).reduce(0) { $0 + $1.total }
    checksum += loan.effectivePayments(on: date).reduce(0) { $0 + $1.interest }
  }
}
measure("3000 money formats") {
  for index in 0..<3000 { checksum += Int64(Money.format(Int64(index * 12345)).count) }
}
measure("3000 month calculations") {
  for index in 0..<3000 { checksum += Int64(Day.addMonths("2024-01-31", index % 120).count) }
}
print("checksum: \(checksum)")
