namespace OneLedger.Core;

public sealed record PendingInstallment(Installment Installment, string Date, long Principal, long Interest, bool Unscheduled)
{
    public long Total => Principal + Interest;
}

/// Shared calculation for rows, summaries and forecasts. No derived payments are persisted.
public sealed class LoanSnapshot
{
    public Loan Loan { get; }
    public string Date { get; }
    public IReadOnlyList<Installment> Schedule { get; }
    public IReadOnlyList<Payment> Payments { get; }
    private readonly ILookup<int, Payment> paid;
    public IReadOnlyList<PendingInstallment> Pending { get; }
    public long PaidPrincipal { get; }
    public long PaidInterest { get; }
    public long PaidTotal => PaidPrincipal + PaidInterest;
    public bool Closed => Pending.Count == 0;
    public PendingInstallment? Current => Pending.FirstOrDefault(p => !p.Unscheduled) ?? Pending.FirstOrDefault();
    public long UnpaidDueInterest => string.CompareOrdinal(Loan.Start, Date) > 0 ? 0 : Pending.Where(p => !p.Unscheduled && string.CompareOrdinal(p.Installment.Date, Date) <= 0).Sum(p => p.Interest);
    public (long Principal, long Interest) Balance { get; }
    public LoanSnapshot(Loan loan, string date)
    {
        // Archived histories keep their original contract and freeze at the archive date.
        if (loan.ArchivedOn is { } archivedOn) date = Day.Min(date, archivedOn);
        Loan = loan; Date = date; Schedule = loan.Schedule(date); Payments = loan.EffectivePayments(date, Schedule);
        paid = Payments.ToLookup(p => p.Installment);
        PaidPrincipal = Payments.Sum(p => p.Principal); PaidInterest = Payments.Sum(p => p.Interest);
        Pending = Schedule.Select(row =>
        {
            var left = Outstanding(row);
            return new PendingInstallment(row, loan.DueDate(row), left.Principal, left.Interest, loan.IsOnDemand && (!loan.MonthlyOnDemand || row.Number == 0));
        }).Where(p => p.Total > 0).OrderBy(p => p.Date, StringComparer.Ordinal).ThenBy(p => p.Installment.Number).ToArray();
        if (string.CompareOrdinal(loan.Start, date) > 0) { Balance = (loan.Direction == Kinds.Lent ? loan.Principal : 0, 0); return; }
        var balanceRows = loan.MonthlyOnDemand ? loan.MonthlySchedule(date, date) : Schedule;
        var remaining = balanceRows.Select(Outstanding).ToArray();
        var interest = remaining.Sum(p => p.Interest);
        if (loan.Direction == Kinds.Lent && !loan.MonthlyOnDemand)
        {
            var accrued = loan.Method == Kinds.LumpSum ? new[] { loan.SingleSettlement(date, date) } : Schedule.Select(row =>
            {
                var start = row.Number == 1 ? loan.Start : Day.AddMonths(loan.FirstDue, row.Number - 2);
                var earned = Money.Round(row.Interest * (decimal)Day.Days(start, Day.Min(date, row.Date)) / Math.Max(1, Day.Days(start, row.Date)));
                return row with { Principal = 0, Interest = earned };
            });
            interest = accrued.Sum(row => Outstanding(row).Interest);
        }
        Balance = (remaining.Sum(p => p.Principal), interest);
    }
    public (long Principal, long Interest) Outstanding(Installment row) =>
        (Math.Max(0, row.Principal - paid[row.Number].Sum(p => p.Principal)), Math.Max(0, row.Interest - paid[row.Number].Sum(p => p.Interest)));
}
