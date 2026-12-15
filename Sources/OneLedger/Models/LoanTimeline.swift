import LedgerCore

struct LoanTimelineNode: Identifiable, Equatable {
  let title: String
  let date: String?
  var detail = ""
  var emphasized = false
  var openEnded = false
  var id: String { title }
}

struct LoanTimeline {
  static func nodes(for loan: Loan, on date: String = Day.today) -> [LoanTimelineNode] {
    nodes(for: LoanSnapshot(loan: loan, on: date))
  }
  static func nodes(for snapshot: LoanSnapshot) -> [LoanTimelineNode] {
    let loan = snapshot.loan, date = snapshot.date
    let schedule = snapshot.schedule, payments = snapshot.payments
    let pending = snapshot.pending.map(\.installment)
    let start = LoanTimelineNode(title: loan.isPersonalBorrowing ? "借入日" : "起息日", date: loan.start)
    if pending.isEmpty {
      let settled = payments.map(\.date).max()
      return [start, LoanTimelineNode(title: "已结清", date: settled, emphasized: true)]
    }
    if loan.isOnDemand {
      var result = [start]
      if loan.hasMonthlyOnDemandInterest, let next = pending.first(where: { $0.number > 0 }) {
        let due = loan.dueDate(for: next)
        let title = due < date ? (loan.direction == .lent ? "待收利息" : "待付利息") : (loan.direction == .lent ? "下次收息" : "下次付息")
        result.append(LoanTimelineNode(title: title, date: due, detail: "第 \(next.number) 期", emphasized: true))
      }
      if !snapshot.pending.contains(where: { $0.principal > 0 }) {
        result.append(LoanTimelineNode(title: "本金已还清", date: payments.filter { $0.principal > 0 }.map(\.date).max()))
      } else {
        result.append(LoanTimelineNode(title: "本金随时归还", date: nil, detail: "无固定到期日", openEnded: true))
      }
      return result
    }
    guard let next = pending.first, let final = schedule.max(by: { (loan.dueDate(for: $0), $0.number) < (loan.dueDate(for: $1), $1.number) }) else { return [start] }
    let due = loan.dueDate(for: next)
    let finalDate = loan.dueDate(for: final)
    if loan.isPersonalBorrowing && loan.method == .lumpSum {
      return [start, LoanTimelineNode(title: "约定还款日", date: due, emphasized: true)]
    }
    let nextTitle = due < date ? (loan.direction == .lent ? "待收款" : "待还款") : "下一期"
    let lastTitle = final.number == schedule.last?.number ? "最后一期" : (loan.direction == .lent ? "最晚收款" : "最晚还款")
    if due == finalDate {
      let detail = next.number == final.number ? "第 \(next.number) 期" : "第 \(next.number) / \(final.number) 期"
      return [start, LoanTimelineNode(title: nextTitle + " / " + lastTitle, date: due, detail: detail, emphasized: true)]
    }
    return [start,
      LoanTimelineNode(title: nextTitle, date: due, detail: "第 \(next.number) 期", emphasized: true),
      LoanTimelineNode(title: lastTitle, date: finalDate, detail: "第 \(final.number) 期")]
  }
}
