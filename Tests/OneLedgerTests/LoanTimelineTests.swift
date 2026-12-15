import XCTest
import LedgerCore
@testable import OneLedger

final class LoanTimelineTests: XCTestCase {
  private func loan(method: RepaymentMethod = .principal) -> Loan {
    Loan(owner: UUID(), person: "测试对象", direction: .lent, principal: 600_000, annualRate: 12,
      months: 6, method: method, start: "2026-09-01", firstDue: "2026-10-20")
  }
  func testFixedLoanShowsStartNextAndFinalDatesAndMergesFinalRemainingPeriod() {
    let loan = loan()
    let nodes = LoanTimeline.nodes(for: loan, on: "2026-10-02")
    XCTAssertEqual(nodes.map(\.title), ["起息日", "下一期", "最后一期"])
    XCTAssertEqual(nodes.map(\.date), ["2026-09-01", "2026-10-20", "2027-03-20"])
    XCTAssertEqual(nodes[1].detail, "第 1 期")
    let final = LoanTimeline.nodes(for: loan, on: "2027-03-01")
    XCTAssertEqual(final.count, 2)
    XCTAssertEqual(final[1].title, "下一期 / 最后一期")
    XCTAssertEqual(final[1].date, "2027-03-20")
  }
  func testOnDemandMonthlyInterestShowsNextInterestWithoutInventedMaturity() {
    var loan = loan(method: .interestOnly); loan.onDemand = true
    let nodes = LoanTimeline.nodes(for: loan, on: "2026-10-02")
    XCTAssertEqual(nodes.map(\.title), ["起息日", "下次收息", "本金随时归还"])
    XCTAssertEqual(nodes[1].date, "2026-10-20")
    XCTAssertNil(nodes.last?.date); XCTAssertEqual(nodes.last?.detail, "无固定到期日")
    XCTAssertEqual(nodes.last?.openEnded, true)
    loan.method = .lumpSum
    XCTAssertEqual(LoanTimeline.nodes(for: loan, on: "2026-10-02").count, 2)
  }
  func testEarlyFullPaymentShowsActualSettlementInsteadOfFuturePlanEnd() throws {
    var loan = loan()
    loan.payments = loan.schedule.map { Payment(installment: $0.number, date: "2026-10-01", principal: $0.principal, interest: $0.interest) }
    try loan.validate()
    let nodes = LoanTimeline.nodes(for: loan, on: "2026-10-02")
    XCTAssertEqual(nodes.map(\.title), ["起息日", "已结清"])
    XCTAssertEqual(nodes.last?.date, "2026-10-01")
  }
  func testRepaidOnDemandPrincipalDoesNotStillAppearCallable() throws {
    var loan = loan(method: .interestOnly); loan.onDemand = true
    loan.payments = [Payment(installment: 0, date: "2026-09-15", principal: loan.principal, interest: 0)]
    loan.receipts = [LentReceipt(installment: 1, received: false)]
    try loan.validate()
    let nodes = LoanTimeline.nodes(for: loan, on: "2026-10-02")
    XCTAssertEqual(nodes.last?.title, "本金已还清")
    XCTAssertEqual(nodes.last?.date, "2026-09-15")
    XCTAssertFalse(nodes.last?.openEnded ?? true)
  }
  func testDeferredInstallmentUsesLatestEffectiveDateAndOverdueLabel() throws {
    var loan = loan()
    loan.receipts = [LentReceipt(installment: 1, received: false, deferredDate: "2027-04-20")]
    try loan.validate()
    let nodes = LoanTimeline.nodes(for: loan, on: "2026-10-02")
    XCTAssertEqual(nodes[1].date, "2026-11-20")
    XCTAssertEqual(nodes.last?.title, "最晚收款")
    XCTAssertEqual(nodes.last?.date, "2027-04-20")
    XCTAssertEqual(nodes.last?.detail, "第 1 期")
    loan.direction = .borrowed; loan.receipts = nil
    loan.payments = [Payment(installment: 1, date: "2026-10-20", principal: 1, interest: 0)]
    let overdue = LoanTimeline.nodes(for: loan, on: "2026-11-01")
    XCTAssertEqual(overdue[1].title, "待还款")
    XCTAssertEqual(overdue[1].date, "2026-10-20")
  }
  func testExpiredMonthlyInterestAdvancesTimelineToNextPeriod() {
    var loan = loan(method: .interestOnly); loan.onDemand = true
    let nodes = LoanTimeline.nodes(for: loan, on: "2026-11-01")
    XCTAssertEqual(nodes[1].title, "下次收息")
    XCTAssertEqual(nodes[1].date, "2026-11-20")
    XCTAssertEqual(nodes[1].detail, "第 2 期")
  }
}
