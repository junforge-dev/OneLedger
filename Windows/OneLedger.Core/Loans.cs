using System.Text.Json.Serialization;

namespace OneLedger.Core;

public sealed class Payment : Extensible
{
    [JsonRequired] public Guid Id { get; set; } = Guid.NewGuid();
    [JsonRequired] public int Installment { get; set; }
    [JsonRequired] public string Date { get; set; } = Day.Today;
    [JsonRequired] public long Principal { get; set; }
    [JsonRequired] public long Interest { get; set; }
}
public sealed class LentReceipt : Extensible
{
    [JsonRequired] public int Installment { get; set; }
    [JsonRequired] public bool Received { get; set; }
    public string? ReceivedDate { get; set; }
    public string? DeferredDate { get; set; }
    [JsonRequired] public string Note { get; set; } = "";
    [JsonRequired] public List<string> AttachmentSources { get; set; } = [];
    // Swift's default Date encoding: seconds since 2001-01-01, preserved verbatim.
    public double? ReminderAt { get; set; }
}
public sealed class CreditCardInstallment : Extensible
{
    [JsonRequired] public long TotalFee { get; set; }
    [JsonRequired] public bool FeeUpfront { get; set; }
}
public sealed record Installment(int Number, string Date, long Principal, long Interest)
{
    public long Total => Principal + Interest;
}
public sealed class IntroductoryInterest : Extensible
{
    [JsonRequired] public int Months { get; set; }
    [JsonRequired] public decimal AnnualRate { get; set; }
}

public sealed class Loan : Extensible
{
    [JsonRequired] public Guid Id { get; set; } = Guid.NewGuid();
    [JsonRequired] public Guid Owner { get; set; }
    [JsonRequired] public string Person { get; set; } = "";
    [JsonRequired] public string Direction { get; set; } = Kinds.Lent;
    [JsonRequired] public long Principal { get; set; }
    [JsonRequired] public decimal AnnualRate { get; set; }
    [JsonRequired] public int Months { get; set; } = 12;
    [JsonRequired] public string Method { get; set; } = Kinds.InterestOnly;
    [JsonRequired] public string Start { get; set; } = Day.Today;
    [JsonRequired] public string FirstDue { get; set; } = Day.AddMonths(Day.Today, 1);
    [JsonRequired] public string Note { get; set; } = "";
    [JsonRequired] public List<Payment> Payments { get; set; } = [];
    public string? ArchivedOn { get; set; }
    public IntroductoryInterest? IntroductoryInterest { get; set; }
    [JsonIgnore] public bool IsArchived => ArchivedOn is not null;
    public bool RecognizesPrincipal(string date) => !IsArchived && (Direction == Kinds.Lent || string.CompareOrdinal(date, Start) >= 0);
    public List<string>? AttachmentSources { get; set; }
    public List<LentReceipt>? Receipts { get; set; }
    public CreditCardInstallment? CreditCard { get; set; }
    public bool? PersonalBorrowing { get; set; }
    public long? AgreedInterest { get; set; }
    public long? FixedMonthlyInterest { get; set; }
    [JsonIgnore] public bool IsPersonalBorrowing => Direction == Kinds.Borrowed && PersonalBorrowing == true;
    public bool? OnDemand { get; set; }
    [JsonIgnore] public bool IsOnDemand => OnDemand == true && (Method == Kinds.LumpSum || Method == Kinds.InterestOnly);
    [JsonIgnore] public bool MonthlyOnDemand => IsOnDemand && Method == Kinds.InterestOnly;

    public IReadOnlyList<Installment> Schedule(string? on = null)
    {
        var date = on ?? Day.Today;
        if (Months is < 1 or > 360) return [];
        if (CreditCard is { } card)
            return Enumerable.Range(1, Months).Select(i => new Installment(i, Day.AddMonths(FirstDue, i - 1),
                i == Months ? Principal - Principal / Months * (Months - 1) : Principal / Months,
                card.FeeUpfront ? (i == 1 ? card.TotalFee : 0) : i == Months ? card.TotalFee - card.TotalFee / Months * (Months - 1) : card.TotalFee / Months)).ToArray();
        if (MonthlyOnDemand) return MonthlySchedule(date);
        if (Method == Kinds.LumpSum) return [SingleSettlement(date)];
        var interestMonths = IntroductoryInterest?.Months ?? 0;
        if (interestMonths < 0 || interestMonths >= Months) return [];
        var repaymentMonths = Months - interestMonths;
        var rate = AnnualRate / 1200m;
        var growth = 1m;
        // Only the ratio is needed; using the inverse avoids decimal overflow for 100% / 360 months.
        for (var i = 0; i < repaymentMonths; i++) growth /= 1 + rate;
        var fixedAmount = rate == 0 ? Money.Round((decimal)Principal / repaymentMonths) : Money.Round(Principal * rate / (1 - growth));
        var remaining = Principal;
        var result = new List<Installment>();
        for (var i = 1; i <= Months; i++)
        {
            if (IntroductoryInterest is { } phase && i <= phase.Months)
            {
                result.Add(new(i, Day.AddMonths(FirstDue, i - 1), 0, Money.Round(Principal * phase.AnnualRate / 1200m)));
                continue;
            }
            var interest = Money.Round((Method == Kinds.InterestOnly ? Principal : remaining) * rate);
            var principal = i == Months ? remaining : Method switch
            {
                Kinds.InterestOnly => 0,
                Kinds.Principal => Math.Min(remaining, Money.Round((decimal)Principal / repaymentMonths)),
                _ => Math.Min(remaining, Math.Max(0, fixedAmount - interest))
            };
            remaining -= principal;
            result.Add(new(i, Day.AddMonths(FirstDue, i - 1), principal, interest));
        }
        return result;
    }
    internal Installment SingleSettlement(string date, string? cutoff = null)
    {
        var end = IsOnDemand ? Day.Max(Start, date) : FirstDue;
        if (cutoff is not null) end = Day.Min(end, Day.Max(Start, cutoff));
        var balance = Principal;
        var cursor = Start;
        decimal accrued = 0;
        string? settled = null;
        foreach (var payment in Payments.Where(p => p.Principal > 0 && string.CompareOrdinal(p.Date, end) <= 0).OrderBy(p => p.Date))
        {
            accrued += balance * AnnualRate * Day.Days(cursor, payment.Date) / 36500m;
            balance = Math.Max(0, balance - payment.Principal);
            cursor = payment.Date;
            if (balance == 0) { settled = payment.Date; break; }
        }
        accrued += balance * AnnualRate * Day.Days(cursor, end) / 36500m;
        return new(1, settled ?? end, Principal, AgreedInterest ?? Money.Round(accrued));
    }
    internal IReadOnlyList<Installment> MonthlySchedule(string date, string? closingOn = null)
    {
        var first = Day.Parse(FirstDue); var today = Day.Parse(date);
        var elapsed = (today.Year - first.Year) * 12 + today.Month - first.Month;
        // Calendar month components count complete months, truncating toward zero.
        if (elapsed > 0 && first.AddMonths(elapsed) > today) elapsed--;
        if (elapsed < 0 && first.AddMonths(elapsed) < today) elapsed++;
        var horizon = Math.Min(1200, new[] { 12, elapsed + 13, Payments.Select(p => p.Installment).DefaultIfEmpty().Max(), (Receipts ?? []).Select(r => r.Installment).DefaultIfEmpty().Max() }.Max());
        var returns = Payments.Where(p => p.Principal > 0 && string.CompareOrdinal(p.Date, date) <= 0).OrderBy(p => p.Date).ThenBy(p => p.Id).ToArray();
        long returned = 0; string? settled = null;
        foreach (var payment in returns) { returned += payment.Principal; if (returned >= Principal) { settled = payment.Date; break; } }
        if (closingOn is not null) settled = Day.Min(closingOn, settled ?? closingOn);
        var result = new List<Installment>();
        for (var i = 1; i <= horizon; i++)
        {
            var nominalEnd = Day.AddMonths(FirstDue, i - 1);
            var start = i == 1 ? Start : Day.AddMonths(FirstDue, i - 2);
            if (settled is not null && string.CompareOrdinal(settled, start) <= 0) break;
            var end = settled is null ? nominalEnd : Day.Min(nominalEnd, settled);
            var balance = Principal - returns.Where(p => string.CompareOrdinal(p.Date, start) <= 0).Sum(p => p.Principal);
            var cursor = start; decimal weighted = 0;
            foreach (var payment in returns.Where(p => string.CompareOrdinal(p.Date, start) > 0 && string.CompareOrdinal(p.Date, end) <= 0))
            {
                weighted += Math.Max(0, balance) * (decimal)Day.Days(cursor, payment.Date);
                balance -= payment.Principal; cursor = payment.Date;
            }
            weighted += Math.Max(0, balance) * (decimal)Day.Days(cursor, end);
            var days = Math.Max(1, Day.Days(start, nominalEnd));
            var interest = FixedMonthlyInterest is { } fixedAmount
                ? Money.Round(fixedAmount * (decimal)Day.Days(start, end) / days)
                : Money.Round(weighted * AnnualRate / 1200m / days);
            if (interest > 0 || Payments.Any(p => p.Installment == i)) result.Add(new(i, end, 0, interest));
            if (settled == end) break;
        }
        result.Add(new(0, Day.Max(Start, date), Principal, 0));
        return result;
    }
    public LentReceipt? Receipt(int number) => Receipts?.FirstOrDefault(r => r.Installment == number);
    public string DueDate(Installment row) => Direction == Kinds.Lent ? Receipt(row.Number)?.DeferredDate ?? row.Date : row.Date;
    public bool AssumedPaid(Installment row, string date) => (!IsOnDemand || (MonthlyOnDemand && row.Number > 0)) && Receipt(row.Number) is null && string.CompareOrdinal(row.Date, date) < 0 && !Payments.Any(p => p.Installment == row.Number);
    public bool AssumedReceived(Installment row, string date) => Direction == Kinds.Lent && AssumedPaid(row, date);
    public List<Payment> EffectivePayments(string date) => EffectivePayments(date, Schedule(date));
    internal List<Payment> EffectivePayments(string date, IReadOnlyList<Installment> schedule)
    {
        var result = Payments.Where(p => string.CompareOrdinal(p.Date, date) <= 0).ToList();
        var actual = result.ToLookup(p => p.Installment);
        var numbers = Payments.Select(p => p.Installment).ToHashSet();
        var receipts = (Receipts ?? []).ToDictionary(r => r.Installment);
        foreach (var row in schedule)
        {
            var receipt = receipts.GetValueOrDefault(row.Number);
            var received = receipt?.Received == true ? receipt.ReceivedDate : null;
            var assumed = (!IsOnDemand || (MonthlyOnDemand && row.Number > 0)) && receipt is null && string.CompareOrdinal(row.Date, date) < 0 && !numbers.Contains(row.Number);
            if (!assumed && !(received is not null && string.CompareOrdinal(received, date) <= 0)) continue;
            var paid = actual[row.Number];
            var principal = row.Principal - paid.Sum(p => p.Principal);
            var interest = row.Interest - paid.Sum(p => p.Interest);
            if (principal + interest > 0) result.Add(new() { Installment = row.Number, Date = received ?? row.Date, Principal = principal, Interest = interest });
        }
        return result;
    }
    public long Remaining(string date) => !RecognizesPrincipal(date) ? 0 : Principal - EffectivePayments(date).Sum(p => p.Principal);
    public (long Principal, long Interest) Outstanding(Installment row, string date)
    {
        var paid = EffectivePayments(date).Where(p => p.Installment == row.Number).ToArray();
        return (Math.Max(0, row.Principal - paid.Sum(p => p.Principal)), Math.Max(0, row.Interest - paid.Sum(p => p.Interest)));
    }
    public void Validate()
    {
        Check.That(Id != Guid.Empty && !string.IsNullOrWhiteSpace(Person) && (Direction == Kinds.Lent || Direction == Kinds.Borrowed) && Kinds.Methods.Contains(Method), "借贷名称或类型无效");
        Check.That(Principal is > 0 and <= Money.Limit && AnnualRate is >= 0 and <= 100 && decimal.Round(AnnualRate, 6) == AnnualRate && Months is >= 1 and <= 360, "请核对本金、年利率（最多六位小数）和期数");
        Check.That(ArchivedOn is null || Day.Valid(ArchivedOn), "归档日期无效");
        if (IntroductoryInterest is { } phase)
            Check.That(Direction == Kinds.Lent && (Method == Kinds.Annuity || Method == Kinds.Principal) &&
                OnDemand != true && CreditCard is null && FixedMonthlyInterest is null && AgreedInterest is null &&
                phase.Months > 0 && phase.Months < Months && phase.AnnualRate is >= 0 and <= 100 &&
                decimal.Round(phase.AnnualRate, 6) == phase.AnnualRate,
                "先收息后分期仅适用于借出的等额本金或等额本息。两段至少各 1 期，前段年利率为 0 至 100，最多六位小数。");
        Check.That(Day.Valid(Start) && Day.Valid(FirstDue) && ((IsOnDemand && Method == Kinds.LumpSum) || string.CompareOrdinal(FirstDue, Start) > 0), "首期日期须晚于起息日");
        Check.That(OnDemand != true || (IsOnDemand && CreditCard is null), "随借随还只支持先息后本或一次性本息");
        Check.That(PersonalBorrowing != true || (Direction == Kinds.Borrowed && CreditCard is null), "个人借入不能同时记录为机构分期");
        if (AgreedInterest is { } agreement) Check.That(IsPersonalBorrowing && Method == Kinds.LumpSum && AnnualRate == 0 && agreement >= 0 && agreement <= Principal, "约定总利息适用于个人借入的一次性还款，须在零至本金之间，年利率填零");
        if (FixedMonthlyInterest is { } monthly) Check.That(Direction == Kinds.Lent && MonthlyOnDemand && AnnualRate == 0 && CreditCard is null && monthly > 0 && monthly <= Principal, "每月固定利息适用于借出、先息后本、随借随还，年利率填零，金额须大于零且不超过本金");
        if (CreditCard is { } card) Check.That(Direction == Kinds.Borrowed && Method != Kinds.LumpSum && card.TotalFee >= 0 && card.TotalFee <= Principal, "信用卡分期手续费须在零至本金之间");
        Check.Unique(Payments.Select(p => p.Id), "收付款记录重复");
        long remaining = Principal;
        foreach (var p in Payments)
        {
            var valid = MonthlyOnDemand ? p.Installment == 0 ? p.Interest == 0 : p.Installment is >= 1 and <= 1200 && p.Principal == 0 : p.Installment >= 1 && p.Installment <= (Method == Kinds.LumpSum ? 1 : Months);
            Check.That(p.Id != Guid.Empty && valid && p.Principal >= 0 && p.Interest >= 0 && p.Principal <= Principal && p.Interest <= Principal && p.Principal + p.Interest > 0 && Day.Valid(p.Date) && string.CompareOrdinal(p.Date, Start) >= 0, "收付款金额、期数或日期无效");
            Check.That(p.Principal <= remaining, "实收付本金不能超过尚未结清的本金"); remaining -= p.Principal;
        }
        var rows = Schedule();
        Check.Unique((Receipts ?? []).Select(r => r.Installment), "每期只能有一条收款状态");
        foreach (var receipt in Receipts ?? [])
        {
            var row = rows.FirstOrDefault(r => r.Number == receipt.Installment);
            Check.That(Direction == Kinds.Lent && row is not null && (!MonthlyOnDemand || receipt.Installment > 0), "收款状态只能用于借出的有效期数");
            Check.That(!receipt.Received || receipt.ReceivedDate is not null, "请填写收款日期");
            Check.That(receipt.ReceivedDate is null || (Day.Valid(receipt.ReceivedDate) && string.CompareOrdinal(receipt.ReceivedDate, Start) >= 0), "收款日期无效");
            Check.That(receipt.DeferredDate is null || (Day.Valid(receipt.DeferredDate) && string.CompareOrdinal(receipt.DeferredDate, row!.Date) >= 0), "延期不能早于原到期日");
            Check.That(receipt.ReminderAt is null || (!receipt.Received && double.IsFinite(receipt.ReminderAt.Value)), "提醒时间无效");
            Check.Unique(receipt.AttachmentSources, "收款附件重复");
        }
        Check.That(Payments.All(p => rows.Any(r => r.Number == p.Installment)), "收付款对应期数已不存在");
        foreach (var row in rows)
        {
            var paid = Payments.Where(p => p.Installment == row.Number).ToArray();
            Check.That(paid.Sum(p => p.Principal) <= row.Principal && paid.Sum(p => p.Interest) <= row.Interest, "实收付金额不能超过该期本金或利息");
        }
    }
}
