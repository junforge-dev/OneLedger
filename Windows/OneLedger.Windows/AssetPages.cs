using System.Windows;
using System.Windows.Controls;
using OneLedger.Core;

namespace OneLedger.Windows;

internal sealed record AssetItem(Asset Asset, Valuation? Valuation, bool Confirmed = false)
{
    public string Name => Asset.Name;
    public string Account => Asset.Account;
    public string Category => Asset.Category;
    public string Amount => Money.Format(Valuation?.Value);
    public string Cost => Money.Format(Valuation?.HoldingCost);
    public string Gain => Money.Format(Valuation?.Gain);
    public string Date => Valuation?.Date ?? "本月未登记";
    public string State => Confirmed ? "已确认流水" : "待核对";
    public string Note => Valuation?.UserNote ?? "";
}
public partial class MainWindow
{
    private static DataGrid AssetTable(IEnumerable<AssetItem> rows) => Ui.Table(rows, ("名称", "Name", 0), ("平台 / 账户", "Account", 130), ("分类", "Category", 90), ("本月金额", "Amount", 135), ("持仓收益", "Gain", 120), ("登记日期", "Date", 110));
    private void AssetsPage(string? kind)
    {
        if (kind == Kinds.Fund) { FundsPage(); return; }
        Heading(kind == Kinds.Fund ? "基金持仓" : kind == Kinds.Pension ? "个人养老金" : "现金与其他资产", "按月登记余额，未登记金额显示为未知。删除本月记录会保留其他月份的历史。");
        if (kind is null) AddReviewNotice(Kinds.Cash, Kinds.Other, Kinds.Gold, Kinds.Debt);
        else AddReviewNotice(kind);
        var selected = Ledger.Assets.Where(a => a.Owner == owner && (kind is null ? a.Kind != Kinds.Fund && a.Kind != Kinds.Pension : a.Kind == kind)).OrderBy(a => a.Name).ToArray();
        var rows = selected.Select(a => new AssetItem(a, Ledger.InMonth(a.Id, month))).ToArray();
        var table = AssetTable(rows);
        var search = new TextBox { Width = 245, Margin = new(0, 0, 12, 0), ToolTip = "搜索名称、代码、平台或分类" };
        search.TextChanged += (_, _) => table.ItemsSource = rows.Where(r => (r.Name + r.Asset.Code + r.Account + r.Category).Contains(search.Text.Trim(), StringComparison.OrdinalIgnoreCase)).ToArray();
        var actions = Ui.Row(search, Ui.Button("＋ 登记资产", () => EditAsset(kind ?? Kinds.Cash), true));
        if (kind == Kinds.Fund) actions.Children.Add(Ui.Button("导入截图", ImportScreenshots));
        if (kind is null) actions.Children.Add(Ui.Button("批量登记现金", CashBalances));
        PageContent.Children.Add(actions);
        if (kind is not null)
        {
            var report = Ledger.Month(month, owner, kind);
            PageContent.Children.Add(Ui.Card("本月持仓", Ui.Text(Money.Format(report.Value), 30, Ui.Accent), Ui.Text($"持仓本金 {Money.Format(report.Cost)}      持仓收益 {Money.Format(report.HoldingGain)}      {rows.Count(r => r.Valuation is not null)} 项已登记", 13, Ui.Muted)));
        }
        PageContent.Children.Add(Ui.Card("账户明细", table, Ui.Row(Ui.Button("查看详情", () => AssetDetails(Ui.Selected<AssetItem>(table).Asset)), Ui.Button("编辑 / 登记本月", () => EditAsset(Ui.Selected<AssetItem>(table).Asset.Kind, Ui.Selected<AssetItem>(table).Asset)), Ui.Button("删除本月记录", () =>
        {
            var item = Ui.Selected<AssetItem>(table);
            if (!Ui.Confirm(this, $"删除“{item.Name}”在 {month} 的估值记录？其他月份和资金流水会保留。")) return;
            store.Update(l => l.DeleteMonth(item.Asset.Id, month)); Refresh();
        }))));
        table.MouseDoubleClick += (_, e) => { if (table.SelectedItem is AssetItem item && e.OriginalSource is DependencyObject source && FindRow(source)) Ui.Safe(() => AssetDetails(item.Asset)); };
        if (rows.Length == 0) PageContent.Children.Add(Ui.Card("开始登记", Ui.Text(kind == Kinds.Pension ? "先登记养老金账户总额，再在详情中补充现金、产品和缴存记录。本金与收益可以留空。" : "登记当前月份的资产，或从 Mac 导入完整备份。", 14, Ui.Muted)));
        if (kind == Kinds.Fund)
        {
            var grouped = rows.Where(r => r.Valuation is not null).GroupBy(r => r.Category).Select(g => new { Category = g.Key, Amount = Money.Format(g.Sum(r => r.Valuation!.Value)), Count = g.Count() }).ToArray();
            if (grouped.Length > 0) PageContent.Children.Add(Ui.Card("投资方向", Ui.Table(grouped, ("分类", "Category", 0), ("持仓金额", "Amount", 180), ("账户数", "Count", 100))));
            AddScreenshotPanel();
        }
    }
    private static bool FindRow(DependencyObject source)
    {
        while (source is not null) { if (source is DataGridRow) return true; source = System.Windows.Media.VisualTreeHelper.GetParent(source); }
        return false;
    }
    private void EditAsset(string kind, Asset? existing = null, Valuation? historical = null, bool creditCard = false)
    {
        creditCard = creditCard || existing?.CreditCardAccount is not null;
        var current = historical ?? (existing is null ? null : Ledger.InMonth(existing.Id, month));
        var editMonth = historical?.Date[..7] ?? month;
        var form = new FormDialog(this, existing is null ? "登记资产" : "编辑资产记录");
        var type = form.Choice("资产类型", existing is null && !creditCard ? Kinds.Assets : new[] { kind }, kind);
        var name = form.Field(creditCard ? "信用卡名称 / 尾号" : "资产 / 基金名称", existing?.Name ?? (creditCard ? "信用卡" : ""));
        var account = form.Field("平台 / 账户", existing?.Account ?? "");
        var code = form.Field("基金代码（可留空）", existing?.Code ?? "");
        var category = form.Choice("投资方向", Ledger.Categories, existing?.Category is { } c && Ledger.Categories.Contains(c) ? c : "待分类");
        var date = form.Date("估值日期 · " + editMonth, current?.Date ?? End);
        var amount = form.Field(creditCard ? "未分期未还金额（元，勿重复计入已登记分期）" : "余额（元）", Money.Input(current?.Value));
        TextBox? statement = null, repayment = null;
        if (creditCard)
        {
            statement = form.Field("出账日（1–31，可留空）", existing?.CreditCardAccount?.StatementDay?.ToString() ?? "");
            repayment = form.Field("还款日（1–31，可留空）", existing?.CreditCardAccount?.RepaymentDay?.ToString() ?? "");
        }
        var cost = form.Field("持仓本金（元，可留空）", Money.Input(current?.Cost));
        var gain = form.Field("持仓收益（元，可为负数或留空）", Money.Input(current?.Gain));
        var pending = form.Field("买入中金额（元，可留空）", Money.Input(current?.Pending));
        var note = form.Field("备注", current?.UserNote ?? "", true);
        if (current?.ScreenshotHoldings is not null) form.Add(Ui.Text("保存人工更正将替换此日期的截图合计；原图仍可在本月截图中查看。", 12, Ui.Muted));
        form.OnSave(() =>
        {
            var day = FormDialog.DateText(date);
            Check.That(day[..7] == editMonth && string.CompareOrdinal(day, Day.Today) <= 0, "估值日期必须位于所选月份，且不能晚于今天");
            var asset = existing is null ? new Asset { Owner = owner } : LedgerJson.Clone(existing);
            asset.Name = name.Text.Trim(); asset.Account = account.Text.Trim(); asset.Code = code.Text.Trim(); asset.Kind = (string)type.SelectedItem; asset.Category = (string)category.SelectedItem;
            int? ParseDay(string? text)
            {
                if (string.IsNullOrWhiteSpace(text)) return null;
                Check.That(int.TryParse(text, out var parsed) && parsed is >= 1 and <= 31, "出账日 / 还款日须为 1 至 31，或留空"); return parsed;
            }
            if (creditCard) asset.CreditCardAccount = new() { StatementDay = ParseDay(statement?.Text), RepaymentDay = ParseDay(repayment?.Text) };
            var value = new Valuation { Asset = asset.Id, Date = day, Value = Money.Parse(amount.Text), Cost = Money.Optional(cost.Text), Gain = Money.Optional(gain.Text), Pending = Money.Optional(pending.Text), Note = note.Text.Trim() };
            store.Update(l =>
            {
                foreach (var image in l.Screenshots(owner, editMonth)) { l.AssetScreenshots ??= []; if (!l.AssetScreenshots.Any(s => s.Key == image.Key)) l.AssetScreenshots.Add(image); }
                if (existing is null && l.MatchingAsset(asset) is { } matched) { asset.Id = matched.Id; value.Asset = matched.Id; }
                l.Assets.RemoveAll(a => a.Id == asset.Id); l.Assets.Add(asset);
                if (historical is not null) l.Valuations.RemoveAll(v => v.Id == historical.Id);
                l.Put(value);
                // An account-total correction cannot leave contradictory product details on that date.
                l.PensionSnapshots?.RemoveAll(s => s.Asset == asset.Id && (s.Date == day || s.Date == historical?.Date));
            });
        });
        if (form.ShowDialog() == true) Refresh();
    }
    private void AssetDetails(Asset original)
    {
        var window = new Window { Owner = this, Title = original.Name, Width = 920, Height = 760, MinWidth = 720, MinHeight = 500, WindowStartupLocation = WindowStartupLocation.CenterOwner };
        var content = new StackPanel { Margin = new(24) }; window.Content = new ScrollViewer { Content = content, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
        void Render()
        {
            content.Children.Clear(); var asset = Ledger.Assets.Single(a => a.Id == original.Id);
            content.Children.Add(Ui.Text(asset.Name, 24)); content.Children.Add(Ui.Text(asset.Account + " · " + asset.Kind + " · " + asset.Code, 13, Ui.Muted));
            var values = Ledger.Valuations.Where(v => v.Asset == asset.Id).OrderByDescending(v => v.Date).Select(v => new AssetItem(asset, v)).ToArray();
            var history = Ui.Table(values, ("日期", "Date", 110), ("金额", "Amount", 140), ("本金", "Cost", 140), ("持仓收益", "Gain", 130), ("备注", "Note", 0));
            if (asset.CreditCardAccount is { } card) content.Children.Add(Ui.Text($"信用卡未分期余额 · 出账日 {card.StatementDay?.ToString() ?? "—"} 日 · 还款日 {card.RepaymentDay?.ToString() ?? "—"} 日", 13, Ui.Muted));
            content.Children.Add(Ui.Card("估值历史", history, Ui.Row(Ui.Button("编辑选中日期", () => { EditAsset(asset.Kind, asset, Ui.Selected<AssetItem>(history).Valuation); Render(); }), Ui.Button("登记本月", () => { EditAsset(asset.Kind, asset); Render(); }))));
            if (asset.Kind == Kinds.Pension) PensionDetails(content, asset, Render);
            else
            {
                var flows = Ledger.Flows.Where(f => f.Asset == asset.Id).OrderByDescending(f => f.Date).Select(f => new FlowItem(f)).ToArray();
                var table = Ui.Table(flows, ("日期", "Date", 130), ("类型", "Kind", 150), ("金额", "Amount", 0));
                content.Children.Add(Ui.Card("资金流水", table, Ui.Row(Ui.Button("登记流水", () => { EditFlow(asset); Render(); }), Ui.Button("编辑流水", () => { EditFlow(asset, Ui.Selected<FlowItem>(table).Flow); Render(); }), Ui.Button("删除流水", () =>
                {
                    var item = Ui.Selected<FlowItem>(table).Flow;
                    if (!Ui.Confirm(window, "删除这笔流水？")) return;
                    store.Update(l => { l.Flows.RemoveAll(f => f.Id == item.Id); l.Confirmations.RemoveAll(c => c.Asset == item.Asset && c.Month == item.Date[..7]); }); Render(); Refresh();
                }))));
            }
        }
        Render(); window.ShowDialog(); Refresh();
    }
    private sealed record FlowItem(InvestmentFlow Flow)
    {
        public string Date => Flow.Date; public string Kind => Flow.Kind; public string Amount => Money.Format(Flow.Amount);
    }
    private void EditFlow(Asset asset, InvestmentFlow? existing = null)
    {
        var form = new FormDialog(this, "资金流水"); var date = form.Date("交易日期", existing?.Date ?? End);
        var kind = form.Choice("类型", Kinds.Flows, existing?.Kind ?? "申购"); var amount = form.Field("金额（元）", Money.Input(existing?.Amount));
        form.OnSave(() =>
        {
            var flow = existing is null ? new InvestmentFlow { Asset = asset.Id } : LedgerJson.Clone(existing);
            flow.Date = FormDialog.DateText(date); flow.Kind = (string)kind.SelectedItem; flow.Amount = Money.Parse(amount.Text);
            Check.That(string.CompareOrdinal(flow.Date, Day.Today) <= 0, "交易日期不能晚于今天");
            store.Update(l => { l.Flows.RemoveAll(f => f.Id == flow.Id); l.Flows.Add(flow); l.Confirmations.RemoveAll(c => c.Asset == asset.Id && (c.Month == flow.Date[..7] || c.Month == existing?.Date[..7])); });
        }); form.ShowDialog();
    }
    private void PensionDetails(StackPanel content, Asset asset, Action render)
    {
        var snapshots = (Ledger.PensionSnapshots ?? []).Where(s => s.Asset == asset.Id).OrderByDescending(s => s.Date).Select(s => new { Snapshot = s, s.Date, Total = Money.Format(s.Total), Cash = Money.Format(s.Cash), Gain = Money.Format(s.Gain), Holdings = string.Join("；", s.Holdings.Select(h => h.Name + " " + Money.Format(h.Value))) }).ToArray();
        var table = Ui.Table(snapshots, ("日期", "Date", 110), ("总额", "Total", 130), ("现金", "Cash", 120), ("产品明细", "Holdings", 0));
        content.Children.Add(Ui.Card("养老金账户明细", table, Ui.Button("登记本月产品明细", () => { EditPension(asset); render(); })));
        var moves = (Ledger.PensionMovements ?? []).Where(m => m.Asset == asset.Id).OrderByDescending(m => m.Date).Select(m => new PensionMoveItem(m)).ToArray();
        var movementTable = Ui.Table(moves, ("日期", "Date", 120), ("类型", "Kind", 120), ("金额", "Amount", 150), ("备注", "Note", 0));
        content.Children.Add(Ui.Card("缴存与领取", movementTable, Ui.Row(Ui.Button("登记缴存 / 领取", () => { EditPensionMovement(asset); render(); }), Ui.Button("删除选中流水", () =>
        {
            var item = Ui.Selected<PensionMoveItem>(movementTable).Movement;
            if (!Ui.Confirm(this, "删除这笔养老金流水？")) return;
            store.Update(l => { l.PensionMovements?.RemoveAll(m => m.Id == item.Id); l.Confirmations.RemoveAll(c => c.Asset == asset.Id && c.Month == item.Date[..7]); }); render();
        }))));
    }
    private sealed record PensionMoveItem(PensionMovement Movement)
    {
        public string Date => Movement.Date; public string Kind => Movement.Kind; public string Amount => Money.Format(Movement.Amount); public string Note => Movement.Note;
    }
    private void EditPension(Asset asset)
    {
        var prior = (Ledger.PensionSnapshots ?? []).Where(s => s.Asset == asset.Id && s.Date[..7] == month).MaxBy(s => s.Date);
        var form = new FormDialog(this, "养老金账户明细"); var date = form.Date("日期 · " + month, prior?.Date ?? End);
        var total = form.Field("账户总额（元）", Money.Input(prior?.Total ?? Ledger.InMonth(asset.Id, month)?.Value));
        var cash = form.Field("账户内现金（元）", Money.Input(prior?.Cash ?? 0)); var gain = form.Field("累计收益（元，可留空）", Money.Input(prior?.Gain));
        var holdings = form.Field("产品明细：每行 名称 | 金额 | 收益（收益可留空）", string.Join("\n", (prior?.Holdings ?? []).Select(h => $"{h.Name} | {Money.Input(h.Value)} | {Money.Input(h.Gain)}")), true);
        form.OnSave(() =>
        {
            var snapshot = prior is null ? new PensionSnapshot { Asset = asset.Id } : LedgerJson.Clone(prior);
            snapshot.Date = FormDialog.DateText(date); snapshot.Total = Money.Parse(total.Text); snapshot.Cash = Money.Parse(cash.Text); snapshot.Gain = Money.Optional(gain.Text);
            if (prior is not null && snapshot.Date != prior.Date) snapshot.Id = Guid.NewGuid();
            Check.That(snapshot.Date[..7] == month && string.CompareOrdinal(snapshot.Date, Day.Today) <= 0, "请选择本月内的有效日期");
            snapshot.Holdings = holdings.Text.Split('\n').Where(s => !string.IsNullOrWhiteSpace(s)).Select(line =>
            {
                var parts = line.Split('|').Select(s => s.Trim()).ToArray(); Check.That(parts.Length is 2 or 3, "产品格式：名称 | 金额 | 收益");
                return new PensionHolding { Name = parts[0], Value = Money.Parse(parts[1]), Gain = parts.Length == 3 ? Money.Optional(parts[2]) : null };
            }).ToList();
            store.Update(l => l.PutPension(snapshot));
        }); form.ShowDialog();
    }
    private void EditPensionMovement(Asset asset)
    {
        var form = new FormDialog(this, "养老金缴存 / 领取"); var date = form.Date("日期", End); var kind = form.Choice("类型", new[] { "缴存", "领取" }, "缴存");
        var amount = form.Field("金额（元）"); var note = form.Field("备注");
        form.OnSave(() =>
        {
            var movement = new PensionMovement { Asset = asset.Id, Date = FormDialog.DateText(date), Kind = (string)kind.SelectedItem, Amount = Money.Parse(amount.Text), Note = note.Text.Trim() };
            Check.That(string.CompareOrdinal(movement.Date, Day.Today) <= 0, "日期不能晚于今天");
            store.Update(l => { l.PensionMovements ??= []; l.PensionMovements.Add(movement); l.Confirmations.RemoveAll(c => c.Asset == asset.Id && c.Month == movement.Date[..7]); });
        }); form.ShowDialog();
    }
}
