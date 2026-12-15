namespace OneLedger.Core;

public enum BalanceStatus { Missing, Activity, Carried, Cleared, New, Recorded }

public sealed record BalanceLine(Asset Asset, string OwnerName, Valuation? Previous, Valuation? Current, BalanceStatus Status)
{
    public bool Pending => Status is BalanceStatus.Missing or BalanceStatus.Activity or BalanceStatus.Carried;
    public string Label => Status switch
    {
        BalanceStatus.Missing => "未计入", BalanceStatus.Activity => "有流水待估值",
        BalanceStatus.Carried => "沿用", BalanceStatus.Cleared => "已清零",
        BalanceStatus.New => "新增登记", _ => "已登记"
    };
}

public sealed record BalanceChange(string Category, long Previous, long Current, bool Liability = false)
{
    public long Impact => Liability ? Previous - Current : Current - Previous;
}

public sealed record BalanceReview(string Date, string PreviousDate, Totals? Previous, Totals Current, List<BalanceLine> Lines)
{
    public int PendingCount => Lines.Count(l => l.Pending);
    public long? NetChange => Current.Net - Previous?.Net;
    public BalanceChange[] Changes => Previous is not { } p ? [] :
    [
        new("基金", p.Funds, Current.Funds), new("现金与存款", p.Cash, Current.Cash),
        new("个人养老金", p.Pension, Current.Pension), new("黄金及其他", p.Other, Current.Other),
        new("借出本金", p.Lent, Current.Lent), new("总负债", p.Debt, Current.Debt, true)
    ];
}

public sealed partial class Ledger
{
    // Mirror LedgerCore.reportedAssetValues. Carry a whole category per book, never
    // individual positions. Month editing, screenshots and return calculations use actuals.
    public Dictionary<Guid, Valuation> ReportedAssetValues(string date)
    {
        var groups = Assets.ToDictionary(a => a.Id, a => (a.Owner, a.Kind));
        var newest = new Dictionary<(Guid, string), string>();
        var latest = new Dictionary<Guid, Valuation>();
        foreach (var value in Valuations)
        {
            if (string.CompareOrdinal(value.Date, date) > 0 || !groups.TryGetValue(value.Asset, out var group)) continue;
            var source = value.Date[..7];
            if (group.Kind == Kinds.Debt && source != date[..7]) continue;
            if (!newest.TryGetValue(group, out var month) || string.CompareOrdinal(source, month) > 0)
                newest[group] = source;
            if (!latest.TryGetValue(value.Asset, out var old) || string.CompareOrdinal(value.Date, old.Date) > 0)
                latest[value.Asset] = value;
        }
        return latest.Where(v => newest[groups[v.Key]] == v.Value.Date[..7]).ToDictionary(v => v.Key, v => v.Value);
    }

    public BalanceReview Review(Guid? owner, string date)
    {
        var prior = Day.MonthEnd(Day.PreviousMonth(date[..7]));
        var before = ReportedAssetValues(prior);
        var now = ReportedAssetValues(date);
        var names = People.ToDictionary(p => p.Id, p => p.Name);
        bool InRange(string day) => string.CompareOrdinal(day, prior) > 0 && string.CompareOrdinal(day, date) <= 0;
        var moved = Flows.Where(f => InRange(f.Date)).Select(f => f.Asset).ToHashSet();
        moved.UnionWith((PensionMovements ?? []).Where(m => InRange(m.Date)).Select(m => m.Asset));
        var lines = new List<BalanceLine>();
        var old = Totals(owner, prior, before);
        var hasPrior = old.Lent != 0 || old.Debt != 0;
        foreach (var asset in Assets.Where(a => owner is null || a.Owner == owner))
        {
            var previous = before.GetValueOrDefault(asset.Id);
            var current = now.GetValueOrDefault(asset.Id);
            hasPrior |= previous is not null;
            BalanceStatus status;
            if (current is not null && InRange(current.Date))
                status = current.Value == 0 ? BalanceStatus.Cleared : previous is null ? BalanceStatus.New : BalanceStatus.Recorded;
            else if (moved.Contains(asset.Id)) status = BalanceStatus.Activity;
            else if (previous is not null && previous.Value != 0)
                status = current is null ? BalanceStatus.Missing : BalanceStatus.Carried;
            else continue;
            lines.Add(new(asset, names[asset.Owner], previous, current, status));
        }
        return new(date, prior, hasPrior ? old : null, Totals(owner, date, now),
            lines.OrderByDescending(l => l.Pending).ThenBy(l => l.Current is not null)
            .ThenBy(l => l.OwnerName).ThenBy(l => l.Asset.Kind).ThenBy(l => l.Asset.Account)
            .ThenBy(l => l.Asset.Name).ThenBy(l => l.Asset.Code).ToList());
    }
}
