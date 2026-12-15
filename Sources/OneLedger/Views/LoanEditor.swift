import AppKit
import UniformTypeIdentifiers
import LedgerCore
import SwiftUI

struct LoanEditor: View {
  let store: LedgerStore
  let existing: Loan?
  @Environment(\.dismiss) private var dismiss
  @State private var owner: UUID
  private let direction: LoanDirection
  @State private var personalBorrowing = false
  @State private var interestMode = 0
  @State private var fixedInterest = ""
  @State private var staged = false
  @State private var introductoryMonths = 6
  @State private var introductoryRate = "6"
  @State private var fixedMonthly = false
  @State private var monthlyInterest = ""
  @State private var creditCard = false
  @State private var totalFee = "0"
  @State private var feeUpfront = false
  @State private var paidPeriods = 0
  @State private var person = ""
  @State private var borrowingName = ""
  @State private var amount = ""
  @State private var rate = "6"
  @State private var months = 12
  @State private var onDemand = false
  @State private var method: RepaymentMethod = .interestOnly
  @State private var start = Date()
  @State private var first = Calendar.current.date(byAdding: .month, value: 1, to: Date())!
  @State private var note = ""
  @State private var attachments: [URL] = []
  @State private var error = ""
  init(store: LedgerStore, direction: LoanDirection, loan: Loan? = nil, personalBorrowing: Bool = false, person: String = "") {
    self.store = store
    self.existing = loan
    _owner = State(initialValue: loan?.owner ?? store.owner ?? store.people[0].id)
    self.direction = loan?.direction ?? direction
    _personalBorrowing = State(initialValue: loan?.isPersonalBorrowing ?? personalBorrowing)
    _person = State(initialValue: person)
    if personalBorrowing && loan == nil {
      _rate = State(initialValue: "0")
      _method = State(initialValue: .lumpSum)
    }
    _interestMode = State(initialValue: loan?.agreedInterest != nil ? 2 : (loan?.annualRate ?? 0) > 0 ? 1 : 0)
    _fixedMonthly = State(initialValue: loan?.fixedMonthlyInterest != nil)
    _monthlyInterest = State(initialValue: loan?.fixedMonthlyInterest.map(Money.input) ?? "")
    _fixedInterest = State(initialValue: loan?.agreedInterest.map(Money.input) ?? "")
    if let loan {
      _person = State(initialValue: loan.person)
      _borrowingName = State(initialValue: loan.borrowingTitle)
      _amount = State(initialValue: Money.input(loan.principal))
      _rate = State(initialValue: NSDecimalNumber(decimal: loan.annualRate).stringValue)
      _staged = State(initialValue: loan.introductoryInterest != nil)
      _introductoryMonths = State(initialValue: loan.introductoryInterest?.months ?? 6)
      _introductoryRate = State(initialValue: NSDecimalNumber(decimal: loan.introductoryInterest?.annualRate ?? loan.annualRate).stringValue)
      _months = State(initialValue: loan.months - (loan.introductoryInterest?.months ?? 0))
      _method = State(initialValue: loan.method)
      _start = State(initialValue: Day.date(loan.start) ?? Date())
      _first = State(initialValue: Day.date(loan.firstDue) ?? Date())
      _onDemand = State(initialValue: loan.isOnDemand)
      _note = State(initialValue: loan.note)
      _creditCard = State(initialValue: loan.creditCard != nil)
      _totalFee = State(initialValue: Money.input(loan.creditCard?.totalFee ?? 0))
      _feeUpfront = State(initialValue: loan.creditCard?.feeUpfront ?? false)
    }
  }
  private var supportsOnDemand: Bool { !staged && !creditCard && (method == .lumpSum || method == .interestOnly) }
  private var usesOnDemand: Bool { supportsOnDemand && onDemand }
  private var loan: Loan? { try? makeLoan() }
  private func makeLoan() throws -> Loan {
    guard !staged || ((1...359).contains(months) && (1...359).contains(introductoryMonths)) else {
      throw LedgerError.invalid("前段月数与后段期数均须为 1 至 359")
    }
    let termMonths = staged ? months + introductoryMonths : !creditCard && (method == .lumpSum || usesOnDemand) ? 1 : months
    guard let principal = Money.parse(amount), (1...360).contains(termMonths), paidPeriods >= 0 else {
      throw LedgerError.invalid("请填写有效本金与期数，金额最多保留两位小数")
    }
    let r: Decimal
    if creditCard || fixedMonthly || (personalBorrowing && interestMode != 1) { r = 0 }
    else {
      guard rate.range(of: #"^[0-9]+(?:\.[0-9]{1,6})?$"#, options: .regularExpression) != nil,
            let parsed = Decimal(string: rate, locale: Locale(identifier: "en_US_POSIX")) else {
        throw LedgerError.invalid("年利率格式不正确，最多保留六位小数")
      }
      r = parsed
    }
    var l = Loan(
      id: existing?.id ?? UUID(), owner: owner, person: person.trimmingCharacters(in: .whitespacesAndNewlines), direction: direction, principal: principal, annualRate: creditCard ? 0 : r,
      months: termMonths, method: creditCard ? .principal : method, start: start.ledgerDay, firstDue: first.ledgerDay, note: note)
    l.borrowingName = borrowingName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : borrowingName.trimmingCharacters(in: .whitespacesAndNewlines)
    if staged {
      guard introductoryRate.range(of: #"^[0-9]+(?:\.[0-9]{1,6})?$"#, options: .regularExpression) != nil,
        let initialRate = Decimal(string: introductoryRate, locale: Locale(identifier: "en_US_POSIX")) else {
        throw LedgerError.invalid("请填写前段年利率，最多六位小数")
      }
      l.introductoryInterest = IntroductoryInterest(months: introductoryMonths, annualRate: initialRate)
    }
    if fixedMonthly {
      guard let monthly = Money.parse(monthlyInterest) else { throw LedgerError.invalid("请填写每月约定利息") }
      l.fixedMonthlyInterest = monthly
    }
    l.personalBorrowing = personalBorrowing
    if personalBorrowing && interestMode == 2 {
      guard let interest = Money.parse(fixedInterest) else { throw LedgerError.invalid("请填写约定的总利息金额") }
      l.agreedInterest = interest
    }
    l.onDemand = supportsOnDemand && onDemand
    if creditCard {
      guard let fee = Money.parse(totalFee), fee >= 0, paidPeriods <= months else {
        throw LedgerError.invalid("请核对手续费金额与已还期数")
      }
      l.creditCard = CreditCardInstallment(totalFee: fee, feeUpfront: feeUpfront)
      for row in l.schedule.prefix(existing == nil ? paidPeriods : 0) {
        guard row.date <= Day.today else { throw LedgerError.invalid("已还期数不能包含未来日期") }
        l.payments.append(Payment(installment: row.number, date: row.date, principal: row.principal, interest: row.interest))
      }
    }
    if let existing {
      guard let current = store.ledger.loans.first(where: { $0.id == existing.id }) else {
        throw LedgerError.invalid("这笔借贷记录已不存在")
      }
      return try current.revisingTerms(with: l)
    }
    try l.validate()
    return l
  }
  var body: some View {
    let draft = loan
    let previewSchedule = draft?.schedule ?? []
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        Text((existing == nil ? "新增" : "编辑") + (direction == .borrowed ? (personalBorrowing ? "个人借入" : "贷款") : direction.rawValue))
          .font(.title2.weight(.semibold))
        Spacer()
        Label(store.name(owner), systemImage: "book.closed").foregroundStyle(.secondary).lineLimit(1)
      }
      if direction == .borrowed && !personalBorrowing {
        LedgerSegments(title: "计息方式", selection: $creditCard, options: [(false, "按年利率"), (true, "按总手续费")]).frame(width: 340)
      }
      if direction == .lent {
        LedgerSegments(title: "计息方式", selection: $fixedMonthly,
          options: [(false, "按年利率"), (true, "每月一口价")]).frame(width: 340)
          .onChange(of: fixedMonthly) { _, fixed in
            if fixed { staged = false; method = .interestOnly; onDemand = true }
          }
      }
      HStack(alignment: .top, spacing: 20) {
        Form {
          if direction == .borrowed {
            LedgerChoice(title: "借入类型", selection: $personalBorrowing,
              options: [(false, "贷款"), (true, "个人借入")])
              .onChange(of: personalBorrowing) { _, personal in
                if personal { creditCard = false }
                else { interestMode = 1; fixedInterest = "" }
              }
          }
          if creditCard { CounterpartyField(store: store, owner: owner, person: $person, title: "往来对象 / 银行") }
          else { CounterpartyField(store: store, owner: owner, person: $person, title: personalBorrowing ? "向谁借款" : "往来对象") }
          if direction == .borrowed { LedgerInput("借款名称（选填）", text: $borrowingName) }
          LedgerMoneyInput("本金（元）", text: $amount, emphasized: true)
          if direction == .lent && !fixedMonthly {
            LedgerSegments(title: "还款安排", selection: $staged,
              options: [(false, "常规还款"), (true, "先收息后分期")])
              .onChange(of: staged) { _, enabled in
                if enabled {
                  method = .annuity; onDemand = false; introductoryRate = rate
                }
              }
          }
          if personalBorrowing { startDateField }
          if creditCard {
            LedgerMoneyInput("总手续费（元，免息免手续费填 0）", text: $totalFee)
            LedgerChoice(title: "手续费收取", selection: $feeUpfront, options: [(false, "分期均摊"), (true, "首期收取")])
          } else if staged {
            LedgerIntegerField("前段只收息（月）", value: $introductoryMonths, range: 1...359, presets: [1, 3, 6, 10, 12])
            LedgerInput("前段年利率（%）", text: $introductoryRate)
            LedgerChoice(title: "后段还款方式", selection: $method,
              options: [(.annuity, "等额本息"), (.principal, "等额本金")])
            LedgerIntegerField("后段分期（期）", value: $months, range: 1...359, presets: [1, 3, 6, 10, 12, 24, 36])
            LedgerInput("后段年利率（%）", text: $rate)
          } else if fixedMonthly {
            LedgerMoneyInput("每月利息（元）", text: $monthlyInterest)
            Text("先息后本 · 随借随还").font(.callout)
            Text("部分还本后月息不变，还清当月按天折算。").font(.callout).foregroundStyle(.secondary)
          } else {
            if personalBorrowing {
              LedgerChoice(title: "约定利息", selection: $interestMode,
                options: [(0, "无息"), (1, "按年利率"), (2, "固定总利息")])
                .onChange(of: interestMode) { _, mode in
                  if mode == 2 { method = .lumpSum }
                }
            }
            if !personalBorrowing || interestMode == 1 { LedgerInput("年利率（%）", text: $rate) }
            if personalBorrowing && interestMode == 2 {
              LedgerMoneyInput("约定总利息（元）", text: $fixedInterest)
              Text("还清本金时结清约定利息，提前还款不自动减免。").font(.callout).foregroundStyle(.secondary)
            } else {
              LedgerChoice(title: "还款方式", selection: $method, options: RepaymentMethod.allCases.map { ($0, $0.rawValue) })
            }
          }
          if !fixedMonthly && !staged { repaymentTerm }
          if creditCard && existing == nil { LedgerIntegerField("已还期数", value: $paidPeriods, range: 0...max(0, months), presets: [0, 1, 3, 6, 12].filter { $0 <= months }) }
          if !personalBorrowing { startDateField }
          if creditCard || method != .lumpSum {
            LedgerDateField(staged ? "首期收息日" : usesOnDemand && method == .interestOnly
              ? (direction == .lent ? "首期收息日" : "首期付息日") : "首期还款日", selection: $first)
          }
          DisclosureGroup("备注与附件") {
            LoanNotesFields(note: $note, attachments: $attachments, showsTitle: false)
            if let hashes = existing?.attachmentSources, !hashes.isEmpty {
              LoanAttachmentStrip(store: store, hashes: hashes)
            }
          }
        }.formStyle(.grouped).scrollContentBackground(.hidden)
          .background(Palette.surface, in: RoundedRectangle(cornerRadius: 15, style: .continuous)).frame(width: 360)
        VStack(alignment: .leading, spacing: 16) {
          if let l = draft, let first = previewSchedule.first(where: { $0.number != 0 }) ?? previewSchedule.first {
            Metric(title: creditCard ? "首期应还" : staged ? "首期利息" : l.hasMonthlyOnDemandInterest ? "首月利息" : l.isOnDemand ? (direction == .lent ? "截至今日应收" : "截至今日应还") : method == .lumpSum ? "到期本息" : "首期本息", value: Money.format(first.total), note: l.hasMonthlyOnDemandInterest ? first.date + " · 本金随时归还" : l.isOnDemand ? "随借随还" : first.date)
            if let phase = l.introductoryInterest, let transition = l.firstAmortizingDate {
              VStack(alignment: .leading, spacing: 8) {
                Text("前 \(phase.months) 期只收息 · 后 \(l.months - phase.months) 期\(l.method.rawValue)")
                Text(l.stagedInterestDescription ?? "")
                Text("首期还本息 · " + transition).foregroundStyle(Palette.accent)
              }.font(.callout)
            }
            Text((l.fixedMonthlyInterest != nil ? "每月约定利息 " : l.hasMonthlyOnDemandInterest ? "滚动计划利息 " : creditCard ? "总手续费 " : "总利息 ") + Money.format(l.fixedMonthlyInterest ?? previewSchedule.reduce(0, { $0 + $1.interest }))).font(.headline)
            if previewSchedule.count > 1 {
              Divider()
              HStack {
                Text("还款计划").font(.headline)
                Spacer()
                if !l.isOnDemand { Text("共 \(previewSchedule.count) 期").foregroundStyle(.secondary) }
              }
              ScrollView {
                LazyVStack(spacing: 0) {
                  ForEach(previewSchedule) { row in
                    HStack {
                      Text(l.hasMonthlyOnDemandInterest ? (row.number == 0 ? "本金随时归还" : "\(row.date) · 利息")
                        : l.isOnDemand ? "截至今日" : "第 \(row.number) 期 · \(row.date)")
                        .foregroundStyle(.secondary)
                      Spacer()
                      Text(Money.format(row.total)).fontWeight(.medium)
                    }.monospacedDigit().padding(.vertical, 7)
                  }
                }
              }
            }
          } else {
            EmptyCard(title: "还款计划预览", detail: "填写往来对象、本金和还款条件后显示。", icon: "calendar")
          }
        }.frame(width: 340)
      }
      if supportsOnDemand && onDemand && method == .interestOnly && !fixedMonthly {
        Text((direction == .lent ? "每月收取利息" : "每月支付利息") + "，本金可随时归还。还本当月按实际天数折算。")
          .font(.caption).foregroundStyle(.secondary)
      }

      if !error.isEmpty { Text(error).foregroundStyle(.red) }
      if existing != nil {
        Text("保存后重算计划，并保留已有收付款与附件。")
          .font(.caption).foregroundStyle(.secondary)
      }
      HStack {
        Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
        Text("借贷记录不改变现金余额").font(.callout).foregroundStyle(.secondary)
        Spacer()
        Button(existing == nil ? (direction == .lent ? "保存借出" : personalBorrowing ? "保存个人借入" : "保存贷款") : "保存修改") {
          do {
            let l = try makeLoan()
            try store.saveLoan(l, attachments: attachments, editing: existing != nil)
            dismiss()
          }
          catch { self.error = error.localizedDescription }
        }.buttonStyle(LedgerButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
      }
    }.padding(24).frame(width: 780, height: 700).controlSize(.large).buttonStyle(
      LedgerButtonStyle())
      .background(Palette.canvas)
      .disclosureGroupStyle(LedgerDisclosureStyle())
  }
  private var startDateField: some View {
    LedgerDateField(creditCard ? "分期办理日" : personalBorrowing ? "借入日期" : "起息日", selection: $start)
      .onChange(of: start) { previous, date in
        if existing == nil && first.ledgerDay == Day.addMonths(previous.ledgerDay, 1) {
          first = Day.date(Day.addMonths(date.ledgerDay, 1)) ?? date
        }
      }
  }
  private var repaymentTerm: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(creditCard ? "分期期数" : "归还安排")
        .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
      if supportsOnDemand {
        LedgerSegments(title: "归还安排", selection: $onDemand,
          options: [(false, method == .lumpSum ? "指定到期日" : "约定期限"), (true, "随借随还")])
      }
      if creditCard || (method != .lumpSum && !usesOnDemand) {
        LoanTermField(months: $months)
          .onChange(of: months) { _, n in paidPeriods = min(paidPeriods, max(0, n)) }
      } else if !usesOnDemand {
        LedgerDateField(personalBorrowing ? "约定还款日" : "到期日", selection: $first, showsLabel: false)
      }
    }.padding(.vertical, 3)
  }

}


private struct LoanTermField: View {
  @Binding var months: Int
  private let presets = [1, 3, 6, 10, 12, 24, 36]
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
        ForEach(presets, id: \.self) { count in
          Button { months = count } label: {
            Text("\(count) 期").font(.system(size: 13, weight: months == count ? .semibold : .regular))
              .frame(maxWidth: .infinity, minHeight: 34)
              .foregroundStyle(months == count ? Palette.accent : .primary)
              .background(months == count ? Palette.accent.opacity(0.12) : Color.primary.opacity(0.04),
                in: RoundedRectangle(cornerRadius: 8))
              .contentShape(Rectangle())
          }.buttonStyle(LedgerOptionButtonStyle())
            .accessibilityLabel("期限 \(count) 期")
            .accessibilityAddTraits(months == count ? .isSelected : [])
        }
      }
      HStack(spacing: 10) {
        LedgerIntegerField("自定义期数", value: $months, range: 1...360, presets: [], showsLabel: false)
        Text("期").font(.callout).foregroundStyle(.secondary)
      }
    }
  }
}
