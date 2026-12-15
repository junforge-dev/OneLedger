namespace OneLedger.Core;

public sealed class CashBalanceEntry
{
    public Guid? AssetId { get; set; }
    public string Account { get; set; } = "";
    public string Name { get; set; } = "";
    public string Amount { get; set; } = "";
    public string Note { get; set; } = "";
    public string Reference => Money.Format(PreviousAmount);
    public long? PreviousAmount { get; init; }
    public string LastDate { get; set; } = "";
    public bool IsEmpty => new[] { Account, Name, Amount, Note }.All(string.IsNullOrWhiteSpace);
}
public sealed partial class Ledger
{
    public CashBalanceEntry[] CashSuggestions(Guid owner, string date, IEnumerable<CashBalanceEntry> entries)
    {
        var ids = entries.Select(e => e.AssetId).ToHashSet();
        var names = entries.Select(e => (e.Account.Trim(), Asset.Normalize(string.IsNullOrWhiteSpace(e.Name) ? "余额" : e.Name))).ToHashSet();
        return Review(owner, date).Lines.Where(l => l.Asset.Kind == Kinds.Cash && l.Pending && l.Previous is { Value: > 0 }
                && !ids.Contains(l.Asset.Id) && !names.Contains((l.Asset.Account, Asset.Normalize(l.Asset.Name))))
            .Select(l => new CashBalanceEntry { AssetId = l.Asset.Id, Account = l.Asset.Account, Name = l.Asset.Name,
                LastDate = l.Previous!.Date, PreviousAmount = l.Previous.Value }).ToArray();
    }

    /// Prepare, validate and replace together, including when called outside LedgerStore.Update.
    public int ApplyCashBalances(IEnumerable<CashBalanceEntry> entries, Guid owner, string date)
    {
        Check.That(People.Any(p => p.Id == owner) && Day.Valid(date) && string.CompareOrdinal(date, Day.Today) <= 0, "请选择有效账本和余额日期，日期不能晚于今天");
        var rows = entries.Where(e => !e.IsEmpty).ToArray(); Check.That(rows.Length > 0, "请至少填写一行账户与余额");
        var next = LedgerJson.Clone(this); var seen = new HashSet<Guid>();
        foreach (var image in next.Screenshots(owner, date[..7]))
        {
            next.AssetScreenshots ??= []; if (!next.AssetScreenshots.Any(s => s.Key == image.Key)) next.AssetScreenshots.Add(image);
        }
        foreach (var entry in rows)
        {
            var amount = Money.Parse(entry.Amount);
            Check.That(!string.IsNullOrWhiteSpace(entry.Account) && amount >= 0, "请填写银行 / 账户与有效余额");
            var candidate = new Asset { Owner = owner, Account = entry.Account.Trim(), Name = string.IsNullOrWhiteSpace(entry.Name) ? "余额" : entry.Name.Trim(), Kind = Kinds.Cash };
            Asset asset;
            if (entry.AssetId is { } id)
            {
                asset = next.Assets.SingleOrDefault(a => a.Id == id && a.Owner == owner && a.Kind == Kinds.Cash) ?? throw new InvalidDataException("现金账户已不存在，请重新打开批量登记");
                asset.Account = candidate.Account; asset.Name = candidate.Name;
            }
            else
            {
                asset = next.Assets.FirstOrDefault(a => a.Identity == candidate.Identity) ?? candidate;
                if (!next.Assets.Any(a => a.Id == asset.Id)) next.Assets.Add(asset);
            }
            Check.That(seen.Add(asset.Id), "存在重复的现金记录");
            var value = next.Valuations.FirstOrDefault(v => v.Asset == asset.Id && v.Date == date) ?? new() { Asset = asset.Id, Date = date };
            value.Value = amount; value.Source = null; value.Note = entry.Note.Trim(); next.Put(value);
        }
        next.Validate(); Assets = next.Assets; Valuations = next.Valuations; Confirmations = next.Confirmations; AssetScreenshots = next.AssetScreenshots;
        return rows.Length;
    }
}
