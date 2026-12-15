using System.Text.RegularExpressions;
using System.Diagnostics.CodeAnalysis;

namespace OneLedger.Core;

public static class Check
{
    public static void That([DoesNotReturnIf(false)] bool condition, string message) { if (!condition) throw new InvalidDataException(message); }
    public static void Unique<T>(IEnumerable<T> values, string message) => That(values.Distinct().Count() == values.Count(), message);
}
public sealed partial class Ledger
{
    public void Validate()
    {
        Check.That(Version == 1, "不支持的账本版本");
        Check.That(People is { Count: > 0 } && Assets is not null && Valuations is not null && Flows is not null && Loans is not null && Sources is not null && Categories is not null && Confirmations is not null, "账本缺少必要数据");
        Check.Unique(People!.Select(p => p.Id), "成员重复");
        Check.That(People.All(p => p.Id != Guid.Empty && !string.IsNullOrWhiteSpace(p.Name)), "成员数据无效");
        var owners = People.Select(p => p.Id).ToHashSet();
        var ids = Assets!.Select(a => a.Id).ToHashSet();
        Check.That(Assets.All(a => a.Id != Guid.Empty && owners.Contains(a.Owner) && !string.IsNullOrWhiteSpace(a.Name) && !string.IsNullOrWhiteSpace(a.Account) && a.Code is not null && a.Category is not null && Kinds.Assets.Contains(a.Kind)), "账户归属、名称或类型无效");
        Check.Unique(Assets.Select(a => a.Id), "资产标识重复");
        Check.Unique(Assets.Select(a => a.Identity), "存在重复账户持仓");
        foreach (var asset in Assets.Where(a => a.CreditCardAccount is not null))
        {
            Check.That(asset.Kind == Kinds.Debt, "信用卡账户必须属于负债"); asset.CreditCardAccount!.Validate();
        }
        Check.Unique(Categories!, "分类重复");
        Check.That(Categories!.All(c => !string.IsNullOrWhiteSpace(c)), "分类名称不能为空");
        Check.Unique(Valuations!.Select(v => v.Id), "估值标识重复");
        Check.Unique(Valuations.Select(v => (v.Asset, v.Date)), "同一天的估值重复");
        Check.Unique(Flows!.Select(v => v.Id), "流水标识重复");
        Check.Unique(Loans!.Select(v => v.Id), "借贷标识重复");
        Check.Unique(Sources!.Select(s => s.Id), "原图标识重复");
        Check.Unique(Sources.Select(s => s.File), "原图文件重复");
        var sources = Sources.Select(s => s.Id).ToHashSet();
        Check.That(Sources.All(s => s.Id is not null && Regex.IsMatch(s.Id, "^[a-f0-9]{64}$") && s.File is not null && Regex.IsMatch(s.File, "^" + s.Id + @"\.[a-zA-Z0-9]+$") && Day.Valid(s.ImportedAt) && s.RawText is not null), "原图来源或文件名无效");
        decimal magnitude = 0;
        void Amount(long value, bool positive = false)
        {
            Check.That(value >= (positive ? 0 : -Money.Limit) && value <= Money.Limit, "金额超出支持范围");
            magnitude += Math.Abs((decimal)value);
            Check.That(magnitude <= long.MaxValue / 4m, "账本合计超出支持范围");
        }
        foreach (var value in Valuations)
        {
            Check.That(value.Id != Guid.Empty && ids.Contains(value.Asset) && Day.Valid(value.Date) && value.Note is not null && (value.Source is null || sources.Contains(value.Source)), "估值日期或来源无效");
            Amount(value.Value, true); Amount(value.Cost ?? 0, true); Amount(value.Gain ?? 0); Amount(value.Pending ?? 0, true);
            if (value.ScreenshotHoldings is not { } holdings) continue;
            Check.That(holdings.Count > 0 && Assets.Any(a => a.Id == value.Asset && a.Kind == Kinds.Fund), "截图持仓类型无效");
            Check.Unique(holdings.Select(h => h.Source), "同一原图的持仓重复");
            foreach (var h in holdings)
            {
                Check.That(sources.Contains(h.Source) && Day.Valid(h.Date) && h.Date[..7] == value.Date[..7] && string.CompareOrdinal(h.Date, value.Date) <= 0, "截图持仓日期或来源无效");
                Amount(h.Value, true); Amount(h.Cost ?? 0, true); Amount(h.Gain ?? 0); Amount(h.Pending ?? 0, true);
            }
            var combined = Combine(holdings, value.Asset);
            Check.That(combined.Date == value.Date && combined.Value == value.Value && combined.Cost == value.Cost && combined.Gain == value.Gain && combined.Pending == value.Pending && combined.Source == value.Source, "截图持仓合计与估值不一致");
        }
        foreach (var flow in Flows)
        {
            Check.That(flow.Id != Guid.Empty && ids.Contains(flow.Asset) && Day.Valid(flow.Date) && Kinds.Flows.Contains(flow.Kind) && flow.Amount > 0, "资金流水无效"); Amount(flow.Amount, true);
        }
        Check.That(Confirmations!.All(c => ids.Contains(c.Asset) && Day.Valid(c.Month + "-01")), "月度确认无效");
        Check.Unique((AssetScreenshots ?? []).Select(s => s.Key), "月度截图重复");
        Check.That((AssetScreenshots ?? []).All(s => owners.Contains(s.Owner) && Day.Valid(s.Month + "-01") && Day.Valid(s.Date) && s.Date[..7] == s.Month && sources.Contains(s.Source) && s.Account is not null && s.Note is not null), "月度截图记录无效");
        var pensions = Assets.Where(a => a.Kind == Kinds.Pension).Select(a => a.Id).ToHashSet();
        Check.Unique((PensionSnapshots ?? []).Select(s => s.Id), "养老金明细标识重复");
        Check.Unique((PensionSnapshots ?? []).Select(s => (s.Asset, s.Date)), "养老金明细日期重复");
        Check.Unique((PensionMovements ?? []).Select(s => s.Id), "养老金流水重复");
        foreach (var s in PensionSnapshots ?? [])
        {
            Check.That(s.Id != Guid.Empty && pensions.Contains(s.Asset) && Day.Valid(s.Date) && s.Holdings is { Count: < 1000 } && s.ImageSources.All(sources.Contains), "养老金明细无效");
            Amount(s.Total, true); Amount(s.Cash, true); Amount(s.Gain ?? 0);
            foreach (var h in s.Holdings!) { Check.That(h.Id != Guid.Empty && !string.IsNullOrWhiteSpace(h.Name), "养老金产品名称无效"); Amount(h.Value, true); Amount(h.Gain ?? 0); }
            Check.That(s.Cash + s.Holdings.Sum(h => h.Value) <= s.Total, "养老金产品与现金之和超过账户总额");
        }
        foreach (var movement in PensionMovements ?? [])
        {
            Check.That(movement.Id != Guid.Empty && pensions.Contains(movement.Asset) && Day.Valid(movement.Date) && (movement.Kind == "缴存" || movement.Kind == "领取") && movement.Amount > 0, "养老金缴存或领取无效"); Amount(movement.Amount, true);
        }
        foreach (var person in People)
        {
            var owned = Assets.Where(a => a.Owner == person.Id).Select(a => a.Id).ToHashSet();
            foreach (var year in (PensionMovements ?? []).Where(m => owned.Contains(m.Asset) && m.Kind == "缴存").GroupBy(m => m.Date[..4]))
                Check.That(year.Sum(m => m.Amount) <= 1_200_000, $"{year.Key} 年缴存记录超过 12,000 元，请核对");
        }
        foreach (var loan in Loans)
        {
            Check.That(owners.Contains(loan.Owner), "借贷归属无效"); Amount(loan.Principal, true);
            Amount(loan.AgreedInterest ?? 0, true); Amount(loan.FixedMonthlyInterest ?? 0, true);
            Check.That(loan.Payments is not null && loan.Note is not null, "借贷缺少收付款记录");
            foreach (var p in loan.Payments!) { Amount(p.Principal, true); Amount(p.Interest, true); }
            Check.That((loan.AttachmentSources ?? []).Concat((loan.Receipts ?? []).SelectMany(r => r.AttachmentSources)).All(sources.Contains), "借贷附件来源缺失");
            loan.Validate();
        }
    }
}
