using System.Windows;
using System.Windows.Controls;
using OneLedger.Core;

namespace OneLedger.Windows;

internal sealed record HoldingItem(HoldingSummary Summary)
{
    public string Name => Summary.Name;
    public string Accounts => string.Join("、", Summary.Assets.Select(a => a.Account).Distinct());
    public string Amount => Money.Format(Summary.Value);
    public string Cost => Money.Format(Summary.Cost);
    public string Gain => Money.Format(Summary.Gain);
    public int Count => Summary.Assets.Count;
}
public partial class MainWindow
{
    private string fundSearch = "";
    private string fundCategory = "全部方向";
    private HoldingGrouping fundGrouping;
    private HoldingSort fundSort;
    private bool fundDescending = true;
    private bool hideSmallFunds = true;
    private void FundsPage()
    {
        Heading("基金持仓", "与 Mac 一致：同一基金跨平台汇总后筛选；筛选不改变资产总额。默认隐藏合计不足 2,000 元的基金。");
        AddReviewNotice(Kinds.Fund);
        var assets = Ledger.Assets.Where(a => a.Owner == owner && a.Kind == Kinds.Fund).ToArray();
        var index = new MonthlyValuationIndex(Ledger.Valuations, month, End);
        var report = Ledger.Month(month, owner);
        PageContent.Children.Add(Ui.Card("本月持仓", Ui.Text(Money.Format(report.Value), 32, Ui.Accent), Ui.Text($"持仓本金 {Money.Format(report.Cost)}      持仓收益 {Money.Format(report.HoldingGain)}      {assets.Count(a => index.Values.ContainsKey(a.Id))} 个账户已登记", 13, Ui.Muted)));
        var search = new TextBox { Text = fundSearch, Width = 220, Margin = new(0, 0, 10, 0), ToolTip = "名称、代码、平台或分类" };
        PageContent.Children.Add(Ui.Row(search, Ui.Button("＋ 登记基金", () => EditAsset(Kinds.Fund), true), Ui.Button("导入截图", ImportScreenshots)));
        ComboBox Choice(string[] choices, int selected, int width) => new() { ItemsSource = choices, SelectedIndex = selected, Width = width, Margin = new(0, 0, 10, 0) };
        var categories = new[] { "全部方向" }.Concat(Ledger.Categories).ToArray();
        var category = Choice(categories, Math.Max(0, Array.IndexOf(categories, fundCategory)), 135);
        var grouping = Choice(["按基金", "按投资方向", "按账户"], (int)fundGrouping, 125);
        var sort = Choice(["按金额", "按本金", "按收益"], (int)fundSort, 110);
        var order = Choice(["从高到低", "从低到高"], fundDescending ? 0 : 1, 115);
        var small = new CheckBox { Content = "隐藏小额", IsChecked = hideSmallFunds, VerticalAlignment = VerticalAlignment.Center };
        PageContent.Children.Add(Ui.Row(category, grouping, sort, order, small));
        var table = Ui.Table(Array.Empty<HoldingItem>(), ("名称 / 分组", "Name", 0), ("平台", "Accounts", 125), ("金额", "Amount", 130), ("本金", "Cost", 130), ("持仓收益", "Gain", 130), ("账户数", "Count", 75));
        table.CanUserSortColumns = false; // Amount dropdown sorts underlying cents, not formatted text.
        var coverage = Ui.Text("", 12, Ui.Muted);
        var details = AssetTable(Array.Empty<AssetItem>());
        void SelectGroup()
        {
            var ids = table.SelectedItem is HoldingItem item ? item.Summary.Assets.Select(a => a.Id).ToHashSet() : new HashSet<Guid>();
            details.ItemsSource = assets.Where(a => ids.Contains(a.Id)).Select(a => new AssetItem(a, index.Values.GetValueOrDefault(a.Id))).ToArray();
        }
        void Render()
        {
            fundSearch = search.Text.Trim(); fundCategory = (string)category.SelectedItem; fundGrouping = (HoldingGrouping)grouping.SelectedIndex;
            fundSort = (HoldingSort)sort.SelectedIndex; fundDescending = order.SelectedIndex == 0; hideSmallFunds = small.IsChecked == true;
            var visible = index.VisibleFundIds(assets, owner, hideSmallFunds ? 200_000 : 0);
            var chosen = assets.Where(a => visible.Contains(a.Id) && (fundCategory == "全部方向" || a.Category == fundCategory) && (a.Name + a.Code + a.Account + a.Category).Contains(fundSearch, StringComparison.OrdinalIgnoreCase)).ToArray();
            table.ItemsSource = MonthlyValuationIndex.Sort(index.Summaries(chosen, fundGrouping), fundSort, fundDescending).Select(s => new HoldingItem(s)).ToArray();
            coverage.Text = $"显示 {chosen.Count(a => index.Values.ContainsKey(a.Id))} 个已登记账户 · {assets.Count(a => !visible.Contains(a.Id))} 个账户因小额筛选隐藏 · 未知本金 / 收益始终排在最后";
            SelectGroup();
        }
        table.SelectionChanged += (_, _) => SelectGroup();
        search.TextChanged += (_, _) => Render();
        foreach (var combo in new[] { category, grouping, sort, order }) combo.SelectionChanged += (_, _) => Render();
        small.Checked += (_, _) => Render(); small.Unchecked += (_, _) => Render();
        table.MouseDoubleClick += (_, e) => { if (table.SelectedItem is HoldingItem item && item.Summary.Assets.Count == 1 && e.OriginalSource is DependencyObject source && FindRow(source)) Ui.Safe(() => AssetDetails(item.Summary.Assets[0])); };
        PageContent.Children.Add(Ui.Card("持仓汇总", coverage, table));
        PageContent.Children.Add(Ui.Card("选中分组的账户", details, Ui.Row(Ui.Button("查看历史与流水", () => AssetDetails(Ui.Selected<AssetItem>(details).Asset)), Ui.Button("编辑本月", () => EditAsset(Kinds.Fund, Ui.Selected<AssetItem>(details).Asset)), Ui.Button("删除本月记录", () =>
        {
            var item = Ui.Selected<AssetItem>(details);
            if (!Ui.Confirm(this, $"删除“{item.Name}”在 {month} 的记录？其他月份和资金流水会保留。")) return;
            store.Update(l => l.DeleteMonth(item.Asset.Id, month)); Refresh();
        }))));
        var unrecorded = assets.Where(a => !index.Values.ContainsKey(a.Id)).Select(a => new AssetItem(a, null)).ToArray();
        if (unrecorded.Length > 0)
        {
            var missing = AssetTable(unrecorded);
            PageContent.Children.Add(Ui.Card("本月未登记", missing, Ui.Button("补登选中基金", () => EditAsset(Kinds.Fund, Ui.Selected<AssetItem>(missing).Asset))));
        }
        Render(); AddScreenshotPanel();
    }
}
