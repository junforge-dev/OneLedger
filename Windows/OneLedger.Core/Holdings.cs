namespace OneLedger.Core;

public enum HoldingGrouping { Fund, Category, Account }
public enum HoldingSort { Value, Cost, Gain }
public sealed record HoldingSummary(string Key, string Name, IReadOnlyList<Asset> Assets, long Value, long? Cost, long? Gain);

public sealed class MonthlyValuationIndex
{
    public IReadOnlyDictionary<Guid, Valuation> Values { get; }
    public MonthlyValuationIndex(IEnumerable<Valuation> valuations, string month, string date)
    {
        var values = new Dictionary<Guid, Valuation>();
        foreach (var value in valuations.Where(v => v.Date.StartsWith(month + "-", StringComparison.Ordinal) && string.CompareOrdinal(v.Date, date) <= 0))
            if (!values.TryGetValue(value.Asset, out var old) || string.CompareOrdinal(old.Date, value.Date) < 0) values[value.Asset] = value;
        Values = values;
    }
    public static string FundKey(Asset asset) => asset.Code.Length == 0 ? Asset.Normalize(asset.Name) : asset.Code;
    public HashSet<Guid> VisibleFundIds(IEnumerable<Asset> assets, Guid? owner, long minimum) => assets
        .Where(a => a.Kind == Kinds.Fund && (owner is null || a.Owner == owner)).GroupBy(FundKey)
        .Where(g => !g.Any(a => Values.ContainsKey(a.Id)) || g.Sum(a => Values.GetValueOrDefault(a.Id)?.Value ?? 0) >= minimum)
        .SelectMany(g => g.Select(a => a.Id)).ToHashSet();
    public IReadOnlyList<HoldingSummary> Summaries(IEnumerable<Asset> assets, HoldingGrouping grouping)
        => assets.Where(a => Values.ContainsKey(a.Id)).GroupBy(a => grouping switch { HoldingGrouping.Category => a.Category, HoldingGrouping.Account => a.Account, _ => FundKey(a) }).Select(g =>
        {
            var entries = g.OrderBy(a => a.Account, StringComparer.Ordinal).ThenBy(a => a.Name, StringComparer.Ordinal).ToArray();
            var values = entries.Select(a => Values[a.Id]).ToArray();
            return new HoldingSummary(g.Key, grouping == HoldingGrouping.Fund ? entries.MinBy(a => a.Name, StringComparer.Ordinal)!.Name : g.Key, entries,
                values.Sum(v => v.Value), values.All(v => v.HoldingCost is not null) ? values.Sum(v => v.HoldingCost!.Value) : null,
                values.All(v => v.Gain is not null) ? values.Sum(v => v.Gain!.Value) : null);
        }).ToArray();
    public static IEnumerable<HoldingSummary> Sort(IEnumerable<HoldingSummary> rows, HoldingSort sort, bool descending)
    {
        long? Amount(HoldingSummary row) => sort switch { HoldingSort.Cost => row.Cost, HoldingSort.Gain => row.Gain, _ => row.Value };
        var ordered = rows.OrderBy(r => Amount(r) is null);
        return (descending ? ordered.ThenByDescending(Amount) : ordered.ThenBy(Amount)).ThenBy(r => r.Name, StringComparer.Ordinal);
    }
}
