namespace OneLedger.Core;

public sealed record Totals(long Funds, long Cash, long Pension, long Lent, long Other, long Debt)
{
    public long Assets => Funds + Cash + Pension + Lent + Other;
    public long Net => Assets - Debt;
}
public sealed record MonthlyInvestment(long Value, long? Cost, long? HoldingGain, long NetIn, long Dividends, long Fees, long? Profit, int Missing);

public sealed partial class Ledger
{
    public Totals Totals(Guid? owner, string date) => Totals(owner, date, ReportedAssetValues(date));
    private Totals Totals(Guid? owner, string date, Dictionary<Guid, Valuation> values)
    {
        long funds = 0, cash = 0, pension = 0, lent = 0, other = 0, debt = 0;
        foreach (var asset in Assets.Where(a => owner is null || a.Owner == owner))
        {
            var value = values.GetValueOrDefault(asset.Id)?.Value ?? 0;
            switch (asset.Kind)
            {
                case Kinds.Fund: funds += value; break;
                case Kinds.Cash: cash += value; break;
                case Kinds.Pension: pension += value; break;
                case Kinds.Debt: debt += value; break;
                default: other += value; break;
            }
        }
        foreach (var loan in Loans.Where(l => owner is null || l.Owner == owner))
            if (loan.Direction == Kinds.Lent) lent += loan.Remaining(date); else debt += loan.Remaining(date);
        return new(funds, cash, pension, lent, other, debt);
    }
    public MonthlyInvestment Month(string month, Guid? owner, string kind = Kinds.Fund)
    {
        var end = Day.Min(Day.Today, Day.MonthEnd(month));
        var previous = Day.MonthEnd(Day.PreviousMonth(month));
        long value = 0, cost = 0, gain = 0, net = 0, dividends = 0, fees = 0, profit = 0;
        int active = 0, missing = 0; bool costKnown = true, gainKnown = true;
        foreach (var asset in Assets.Where(a => a.Kind == kind && (owner is null || a.Owner == owner)))
        {
            var flows = Flows.Where(f => f.Asset == asset.Id && string.CompareOrdinal(f.Date, previous) > 0 && string.CompareOrdinal(f.Date, end) <= 0).ToArray();
            long assetNet, div = 0, fee = 0;
            if (kind == Kinds.Pension)
                assetNet = (PensionMovements ?? []).Where(m => m.Asset == asset.Id && string.CompareOrdinal(m.Date, previous) > 0 && string.CompareOrdinal(m.Date, end) <= 0).Sum(m => m.Kind == "缴存" ? m.Amount : -m.Amount);
            else
            {
                assetNet = flows.Sum(f => f.Kind == "申购" ? f.Amount : f.Kind == "赎回" ? -f.Amount : 0);
                div = flows.Where(f => f.Kind == "现金分红").Sum(f => f.Amount); fee = flows.Where(f => f.Kind == "另付费用").Sum(f => f.Amount);
            }
            net += assetNet; dividends += div; fees += fee;
            var current = InMonth(asset.Id, month, end);
            if (current is null)
            {
                if (kind == Kinds.Pension || flows.Length > 0 || Valuations.Any(v => v.Asset == asset.Id && string.CompareOrdinal(v.Date, end) <= 0) || !Valuations.Any(v => v.Asset == asset.Id)) missing++;
                continue;
            }
            active++; value += current.Value;
            var c = kind == Kinds.Pension ? Money.Principal(current.Value, current.Gain) : current.HoldingCost;
            if (c is { } knownCost) cost += knownCost; else costKnown = false;
            if (current.Gain is { } g) gain += g; else gainKnown = false;
            var prior = Latest(asset.Id, previous);
            if (prior?.Date == previous && current.Date == end && Confirmations.Any(x => x.Asset == asset.Id && x.Month == month) && (kind == Kinds.Pension || ((prior.Pending ?? 0) == 0 && (current.Pending ?? 0) == 0)))
                profit += current.Value - prior.Value - assetNet + div - fee;
            else missing++;
        }
        return new(value, costKnown && active > 0 ? cost : null, gainKnown && active > 0 ? gain : null, net, dividends, fees, missing == 0 && active > 0 ? profit : null, missing);
    }
    public void PutPension(PensionSnapshot snapshot)
    {
        PensionSnapshots ??= [];
        PensionSnapshots.RemoveAll(s => s.Asset == snapshot.Asset && s.Date == snapshot.Date);
        PensionSnapshots.Add(snapshot);
        var note = Valuations.FirstOrDefault(v => v.Asset == snapshot.Asset && v.Date == snapshot.Date)?.UserNote ?? "";
        Put(new() { Asset = snapshot.Asset, Date = snapshot.Date, Value = snapshot.Total, Gain = snapshot.Gain, Source = snapshot.Source, Note = note });
    }
    public Asset? MatchingAsset(Asset incoming)
    {
        var candidates = Assets.Where(a => a.Owner == incoming.Owner && a.Kind == incoming.Kind && a.Account == incoming.Account).ToArray();
        var exact = candidates.FirstOrDefault(a => a.Identity == incoming.Identity);
        if (exact is not null) return exact;
        var names = candidates.Where(a => Asset.Normalize(a.Name) == Asset.Normalize(incoming.Name) && (a.Code.Length == 0 || incoming.Code.Length == 0)).ToArray();
        Check.That(names.Length < 2, "同名持仓对应多个代码，请填写准确代码");
        return names.SingleOrDefault();
    }
    public static Valuation Combine(List<ScreenshotHolding> holdings, Guid asset, string note = "")
    {
        Check.That(holdings.Count > 0, "没有可累计的截图持仓");
        long Sum(IEnumerable<long> values)
        {
            var all = values.ToArray();
            Check.That(all.Sum(v => Math.Abs((decimal)v)) <= Money.Limit, "截图持仓合计超出支持范围");
            return all.Sum();
        }
        var sorted = holdings.OrderBy(h => h.Source, StringComparer.Ordinal).ToList();
        return new() { Asset = asset, Date = sorted.Max(h => h.Date)!, Value = Sum(sorted.Select(h => h.Value)),
            Cost = sorted.All(h => h.HoldingCost is not null) ? Sum(sorted.Select(h => h.HoldingCost!.Value)) : null,
            Gain = sorted.All(h => h.Gain is not null) ? Sum(sorted.Select(h => h.Gain!.Value)) : null,
            Pending = sorted.Any(h => h.Pending is not null) ? Sum(sorted.Select(h => h.Pending ?? 0)) : null,
            Source = sorted.Count == 1 ? sorted[0].Source : null, ScreenshotHoldings = sorted, Note = note };
    }
    public bool ApplyScreenshot(Asset incoming, ScreenshotHolding holding)
    {
        var asset = MatchingAsset(incoming);
        if (asset is null) { asset = incoming; Assets.Add(asset); }
        else if (asset.Code.Length == 0) asset.Code = incoming.Code;
        var month = holding.Date[..7];
        var previous = InMonth(asset.Id, month, Day.MonthEnd(month));
        var holdings = previous?.ScreenshotHoldings?.ToList() ?? (previous?.Source is { } source ? [new() { Source = source, Date = previous.Date, Value = previous.Value, Cost = previous.Cost, Gain = previous.Gain, Pending = previous.Pending }] : new List<ScreenshotHolding>());
        var old = holdings.FirstOrDefault(h => h.Source == holding.Source);
        if (old is not null && old.Date == holding.Date && old.Value == holding.Value && old.Cost == holding.Cost && old.Gain == holding.Gain && old.Pending == holding.Pending) return false;
        holdings.RemoveAll(h => h.Source == holding.Source); holdings.Add(holding);
        Valuations.RemoveAll(v => v.Asset == asset.Id && v.Date[..7] == month);
        Put(Combine(holdings, asset.Id, previous?.UserNote ?? "")); return true;
    }
    public List<AssetScreenshot> Screenshots(Guid owner, string month)
    {
        var result = (AssetScreenshots ?? []).Where(s => s.Owner == owner && s.Month == month).ToList();
        var owned = Assets.Where(a => a.Owner == owner).ToDictionary(a => a.Id);
        void Add(Guid asset, string date, string source)
        {
            if (owned.ContainsKey(asset) && date[..7] == month && !result.Any(s => s.Source == source))
                result.Add(new() { Owner = owner, Month = month, Source = source, Date = date, Account = owned[asset].Account });
        }
        foreach (var v in Valuations) { if (v.Source is { } source) Add(v.Asset, v.Date, source); foreach (var h in v.ScreenshotHoldings ?? []) Add(v.Asset, h.Date, h.Source); }
        foreach (var s in PensionSnapshots ?? []) foreach (var source in s.ImageSources) Add(s.Asset, s.Date, source);
        return result.OrderByDescending(s => s.Date).ToList();
    }
    public void RemoveScreenshot(AssetScreenshot image)
    {
        var ids = Assets.Where(a => a.Owner == image.Owner).Select(a => a.Id).ToHashSet();
        var pensions = (PensionSnapshots ?? []).Where(s => ids.Contains(s.Asset) && s.Date[..7] == image.Month && s.ImageSources.Contains(image.Source)).ToArray();
        var affected = Valuations.Where(v => ids.Contains(v.Asset) && v.Date[..7] == image.Month && (v.Source == image.Source || (v.ScreenshotHoldings ?? []).Any(h => h.Source == image.Source) || pensions.Any(s => s.Asset == v.Asset && s.Date == v.Date))).ToArray();
        foreach (var v in affected)
        {
            Valuations.Remove(v);
            var remaining = v.ScreenshotHoldings?.Where(h => h.Source != image.Source).ToList();
            if (remaining is { Count: > 0 }) Put(Combine(remaining, v.Asset, v.UserNote));
            Confirmations.RemoveAll(c => c.Asset == v.Asset && c.Month == image.Month);
        }
        PensionSnapshots?.RemoveAll(pensions.Contains);
        AssetScreenshots?.RemoveAll(s => s.Key == image.Key);
    }
}
