using System.Text.Json;
using System.Text.Json.Serialization;

namespace OneLedger.Core;

// Preserve additive fields when a backup makes a round trip through Windows.
public abstract class Extensible
{
    [JsonExtensionData] public Dictionary<string, JsonElement>? Extra { get; set; }
}
public static class Kinds
{
    public const string Fund = "基金", Cash = "现金与存款", Pension = "个人养老金", Gold = "黄金", Other = "其他资产", Debt = "其他负债";
    public static readonly string[] Assets = [Fund, Cash, Pension, Gold, Other, Debt];
    public const string Lent = "借出", Borrowed = "借入", InterestOnly = "先息后本", Annuity = "等额本息", Principal = "等额本金", LumpSum = "一次性本息";
    public static readonly string[] Methods = [InterestOnly, Annuity, Principal, LumpSum];
    public static readonly string[] Flows = ["申购", "赎回", "现金分红", "另付费用"];
}
public sealed class Person : Extensible
{
    [JsonRequired] public Guid Id { get; set; } = Guid.NewGuid();
    [JsonRequired] public string Name { get; set; } = "我";
}
public sealed class Asset : Extensible
{
    [JsonRequired] public Guid Id { get; set; } = Guid.NewGuid();
    [JsonRequired] public Guid Owner { get; set; }
    [JsonRequired] public string Account { get; set; } = "";
    [JsonRequired] public string Name { get; set; } = "";
    [JsonRequired] public string Code { get; set; } = "";
    [JsonRequired] public string Kind { get; set; } = Kinds.Fund;
    [JsonRequired] public string Category { get; set; } = "待分类";
    public CreditCardAccount? CreditCardAccount { get; set; }
    [JsonIgnore] public string Identity => $"{Owner}|{Account}|{Kind}|{(Code.Length == 0 ? Normalize(Name) : Code)}";
    public static string Normalize(string value) => string.Concat(value.ToLowerInvariant().Replace('（', '(').Replace('）', ')').Where(c => !char.IsWhiteSpace(c)));
}
public sealed class Valuation : Extensible
{
    [JsonRequired] public Guid Id { get; set; } = Guid.NewGuid();
    [JsonRequired] public Guid Asset { get; set; }
    [JsonRequired] public string Date { get; set; } = Day.Today;
    [JsonRequired] public long Value { get; set; }
    public long? Cost { get; set; }
    public long? Gain { get; set; }
    public long? Pending { get; set; }
    public string? Source { get; set; }
    public List<ScreenshotHolding>? ScreenshotHoldings { get; set; }
    [JsonRequired] public string Note { get; set; } = "";
    [JsonIgnore] public long? HoldingCost => Cost ?? Money.Principal(Value, Gain);
    [JsonIgnore] public string UserNote => Note is "截图核对入账" or "存在买入中交易，金额口径需核对" or "养老金账户总额（含产品明细）" ? "" : Note;
}
public sealed class ScreenshotHolding : Extensible
{
    [JsonRequired] public string Source { get; set; } = "";
    [JsonRequired] public string Date { get; set; } = Day.Today;
    [JsonRequired] public long Value { get; set; }
    public long? Cost { get; set; }
    public long? Gain { get; set; }
    public long? Pending { get; set; }
    [JsonIgnore] public long? HoldingCost => Cost ?? Money.Principal(Value, Gain);
}
public sealed class InvestmentFlow : Extensible
{
    [JsonRequired] public Guid Id { get; set; } = Guid.NewGuid();
    [JsonRequired] public Guid Asset { get; set; }
    [JsonRequired] public string Date { get; set; } = Day.Today;
    [JsonRequired] public string Kind { get; set; } = "申购";
    [JsonRequired] public long Amount { get; set; }
}
public sealed class MonthConfirmation : Extensible
{
    [JsonRequired] public Guid Asset { get; set; }
    [JsonRequired] public string Month { get; set; } = "";
}
public sealed class ImportSource : Extensible
{
    [JsonRequired] public string Id { get; set; } = "";
    [JsonRequired] public string File { get; set; } = "";
    [JsonRequired] public string ImportedAt { get; set; } = Day.Today;
    [JsonRequired] public string RawText { get; set; } = "";
}
public sealed class AssetScreenshot : Extensible
{
    [JsonRequired] public Guid Owner { get; set; }
    [JsonRequired] public string Month { get; set; } = "";
    [JsonRequired] public string Source { get; set; } = "";
    [JsonRequired] public string Date { get; set; } = Day.Today;
    [JsonRequired] public string Account { get; set; } = "";
    [JsonRequired] public string Note { get; set; } = "";
    [JsonIgnore] public string Key => $"{Owner}|{Month}|{Source}";
}
public sealed class PensionHolding : Extensible
{
    [JsonRequired] public Guid Id { get; set; } = Guid.NewGuid();
    [JsonRequired] public string Name { get; set; } = "";
    [JsonRequired] public long Value { get; set; }
    public long? Gain { get; set; }
}
public sealed class PensionSnapshot : Extensible
{
    [JsonRequired] public Guid Id { get; set; } = Guid.NewGuid();
    [JsonRequired] public Guid Asset { get; set; }
    [JsonRequired] public string Date { get; set; } = Day.Today;
    [JsonRequired] public long Total { get; set; }
    public long? Gain { get; set; }
    [JsonRequired] public long Cash { get; set; }
    [JsonRequired] public List<PensionHolding> Holdings { get; set; } = [];
    public string? Source { get; set; }
    public List<string>? Sources { get; set; }
    [JsonIgnore] public IEnumerable<string> ImageSources => (Sources ?? []).Concat(Source is null ? [] : new[] { Source }).Distinct();
}
public sealed class PensionMovement : Extensible
{
    [JsonRequired] public Guid Id { get; set; } = Guid.NewGuid();
    [JsonRequired] public Guid Asset { get; set; }
    [JsonRequired] public string Date { get; set; } = Day.Today;
    [JsonRequired] public string Kind { get; set; } = "缴存";
    [JsonRequired] public long Amount { get; set; }
    [JsonRequired] public string Note { get; set; } = "";
}
public sealed partial class Ledger : Extensible
{
    [JsonRequired] public int Version { get; set; } = 1;
    [JsonRequired] public List<Person> People { get; set; } = [new()];
    [JsonRequired] public List<string> Categories { get; set; } = ["纳斯达克", "海外", "消费", "科技", "债券", "医疗", "新能源", "综合", "待分类"];
    [JsonRequired] public List<Asset> Assets { get; set; } = [];
    [JsonRequired] public List<Valuation> Valuations { get; set; } = [];
    [JsonRequired] public List<InvestmentFlow> Flows { get; set; } = [];
    [JsonRequired] public List<MonthConfirmation> Confirmations { get; set; } = [];
    [JsonRequired] public List<Loan> Loans { get; set; } = [];
    [JsonRequired] public List<ImportSource> Sources { get; set; } = [];
    public List<AssetScreenshot>? AssetScreenshots { get; set; }
    public List<PensionSnapshot>? PensionSnapshots { get; set; }
    public List<PensionMovement>? PensionMovements { get; set; }

    public Valuation? Latest(Guid asset, string date) => Valuations.Where(v => v.Asset == asset && string.CompareOrdinal(v.Date, date) <= 0).MaxBy(v => v.Date);
    public Valuation? InMonth(Guid asset, string month, string? date = null) => Latest(asset, date ?? Day.Min(Day.MonthEnd(month), Day.Today)) is { } v && v.Date.StartsWith(month + "-", StringComparison.Ordinal) ? v : null;
    public void Put(Valuation value)
    {
        Valuations.RemoveAll(v => v.Asset == value.Asset && v.Date == value.Date);
        Valuations.Add(value);
        Confirmations.RemoveAll(c => c.Asset == value.Asset && c.Month == value.Date[..7]);
    }
    public void DeleteMonth(Guid asset, string month)
    {
        Valuations.RemoveAll(v => v.Asset == asset && v.Date.StartsWith(month + "-", StringComparison.Ordinal));
        PensionSnapshots?.RemoveAll(v => v.Asset == asset && v.Date.StartsWith(month + "-", StringComparison.Ordinal));
        Confirmations.RemoveAll(c => c.Asset == asset && c.Month == month);
    }
}
public static class LedgerJson
{
    public static readonly JsonSerializerOptions Options = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
        RespectNullableAnnotations = true,
        MaxDepth = 64
    };
    public static T Clone<T>(T value) => JsonSerializer.Deserialize<T>(JsonSerializer.SerializeToUtf8Bytes(value, Options), Options)!;
}
