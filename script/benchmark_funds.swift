import Foundation
import LedgerCore
// Synthetic data only; never opens a ledger database.
// swiftc -I .build/debug -L .build/debug -lLedgerCore script/benchmark_funds.swift -o /tmp/oneledger-funds
var ledger = Ledger()
let owner = ledger.people[0].id
ledger.assets = (0..<100).map { Asset(owner: owner, account: "账户\($0 % 4)", name: "基金\($0 % 60)", kind: .fund, category: "方向\($0 % 8)") }
for asset in ledger.assets {
  for offset in 0..<36 {
    ledger.valuations.append(Valuation(asset: asset.id, date: Day.addMonths("2023-11-01", offset), value: 10000 + Int64(offset * 100), gain: 2000))
  }
}
let date = "2026-10-03"
var checksum: Int64 = 0
let start = Date()
for _ in 0..<5 {
  let snapshot = MonthlyValuationIndex(valuations: ledger.valuations, month: "2026-10", on: date)
  let all = ledger.assets.filter { snapshot.values[$0.id] != nil }
  let rows = all.sorted { (snapshot.values[$0.id]?.value ?? 0) > (snapshot.values[$1.id]?.value ?? 0) }
  let ids = snapshot.visibleFundIDs(ledger.assets, owner: owner, minimum: 10000)
  for mode in HoldingGrouping.allCases {
    checksum += snapshot.holdingSummaries(rows.filter { ids.contains($0.id) }, grouping: mode).reduce(0) { $0 + $1.value }
  }
}
precondition(checksum == 20250000)
print("100 funds × 36 months, filter/sort/3 group modes ×5: \(Date().timeIntervalSince(start) * 1000) ms; checksum \(checksum)")
