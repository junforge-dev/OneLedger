using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Data;
using System.Windows.Media;
using OneLedger.Core;

namespace OneLedger.Windows;

internal sealed record ReviewRow(BalanceLine Line)
{
    public string Name => Line.Asset.Name;
    public string Source => Line.OwnerName + " · " + Line.Asset.Account;
    public string Kind => Line.Asset.Kind;
    public string Previous => Money.Format(Line.Previous?.Value);
    public string Included => Money.Format(Line.Current?.Value);
    public string Date => Line.Current?.Date ?? "—";
    public string Status => Line.Label;
    public bool Matches(string text) => new[] { Name, Source, Kind, Line.Asset.Code, Status }
        .Any(s => s.Contains(text, StringComparison.CurrentCultureIgnoreCase));
}

public partial class MainWindow
{
    private static string SignedBalance(long value) => (value > 0 ? "+" : "") + Money.Format(value);

    private void AddReviewNotice(params string[] kinds)
    {
        var pending = Ledger.Review(owner, End).Lines.Where(l => l.Pending && kinds.Contains(l.Asset.Kind)).ToList();
        if (pending.Count == 0) return;
        var included = pending.Where(l => l.Current is not null).ToList();
        var text = included.Count > 0
            ? $"总览中有 {included.Count} 项沿用估值，合计 {Money.Format(included.Sum(l => l.Current!.Value))}。下方仅显示本月实际登记。"
            : "有余额未计入本月总览。请检查上次记录和本月流水。";
        PageContent.Children.Add(Ui.Row(Ui.Button($"待核对 {pending.Count} 项", () => OpenReview(false)), Ui.Text(text, 13, Ui.Muted)));
    }

    private static void FormatReviewTable(DataGrid grid, params int[] amounts)
    {
        grid.Columns[0].MinWidth = 153;
        for (var i = 0; i < grid.Columns.Count; i++)
        {
            var style = new Style(typeof(TextBlock));
            style.Setters.Add(new Setter(TextBlock.TextTrimmingProperty, TextTrimming.CharacterEllipsis));
            style.Setters.Add(new Setter(ToolTipService.ToolTipProperty, new Binding("Text")
                { RelativeSource = RelativeSource.Self }));
            if (amounts.Contains(i))
            {
                style.Setters.Add(new Setter(TextBlock.TextAlignmentProperty, TextAlignment.Right));
                grid.Columns[i].HeaderStyle = new Style(typeof(System.Windows.Controls.Primitives.DataGridColumnHeader),
                    (Style)Application.Current.FindResource(typeof(System.Windows.Controls.Primitives.DataGridColumnHeader)))
                {
                    Setters = { new Setter(Control.HorizontalContentAlignmentProperty, HorizontalAlignment.Right) }
                };
            }
            ((DataGridTextColumn)grid.Columns[i]).ElementStyle = style;
        }
    }

    private void OpenReview(bool family)
    {
        while (true)
        {
            BalanceLine? selected = null;
            var report = Ledger.Review(family ? null : owner, End);
            var window = ReviewWindow(report, family, line => selected = line);
            window.ShowDialog();
            if (selected is null) return;
            if (family)
            {
                BookPicker.SelectedValue = selected.Asset.Owner;
                Navigate("overview");
                return;
            }
            var asset = selected.Asset;
            EditAsset(asset.Kind, asset);
        }
    }

    private Window ReviewWindow(BalanceReview report, bool family, Action<BalanceLine> select, bool changes = false)
    {
        var window = new Window { Owner = this, Title = "余额核对", Width = 1040, Height = 635,
            MinWidth = 830, MinHeight = 490, WindowStartupLocation = WindowStartupLocation.CenterOwner };
        window.SourceInitialized += WindowPlacement.FitOnOpen;
        var panel = new DockPanel();
        window.Content = new Border { Padding = new(22), Background = new SolidColorBrush(Color.FromRgb(247, 248, 247)), Child = panel };
        void Add(UIElement item, Dock edge) { DockPanel.SetDock(item, edge); panel.Children.Add(item); }
        var header = new DockPanel();
        var summary = Ui.Text(report.NetChange is { } change ? "较上月末  " + SignedBalance(change) : "没有上月末余额", 18, Ui.Accent);
        DockPanel.SetDock(summary, Dock.Right); header.Children.Add(summary);
        header.Children.Add(Ui.Text((family ? "家庭 · 全部账本" : ScopeLabel.Text) + "   /   " + report.Date, 20));
        Add(header, Dock.Top);

        var rows = report.Lines.Select(l => new ReviewRow(l)).ToArray();
        var table = Ui.Table(rows, ("资产", "Name", 0), ("账本 / 账户", "Source", 156), ("类别", "Kind", 101),
            ("上月末", "Previous", 131), ("总览计入", "Included", 131), ("估值日期", "Date", 105), ("状态", "Status", 104));
        FormatReviewTable(table, 3, 4);
        var mode = new ComboBox { ItemsSource = new[] { $"待核对  {report.PendingCount}", $"全部余额  {rows.Length}", "净资产变动明细" },
            SelectedIndex = changes ? 2 : report.PendingCount > 0 ? 0 : report.Previous is null ? 1 : 2, Width = 178, Margin = new(0, 0, 12, 0) };
        var search = new TextBox { Width = 225, ToolTip = "搜索账本、账户、资产、代码或状态" };
        System.Windows.Automation.AutomationProperties.SetName(search, "搜索账本、账户、资产、代码或状态");
        var hint = Ui.Text("搜索", 13, Ui.Muted); hint.Margin = new(10, 9, 10, 0);
        Add(Ui.Row(mode, hint, search), Dock.Top);
        var action = Ui.Button(family ? "查看账本" : "补登记", () =>
        {
            var row = Ui.Selected<ReviewRow>(table);
            if (!family && !row.Line.Pending) return;
            select(row.Line); window.Close();
        }, true);
        var done = Ui.Button("完成", window.Close);
        var buttons = Ui.Row(action, done); buttons.HorizontalAlignment = HorizontalAlignment.Right;
        Add(buttons, Dock.Bottom);
        var description = Ui.Text("", 13, Ui.Muted);
        Add(description, Dock.Bottom);
        var body = new Grid { Background = Brushes.White, Margin = new(0, 0, 0, 12) };
        panel.Children.Add(body);
        var impacts = report.Changes.Select(c => new { c.Category, Previous = Money.Format(c.Previous),
            Current = Money.Format(c.Current), Impact = SignedBalance(c.Impact) }).ToList();
        if (report.NetChange is { } delta)
            impacts.Add(new { Category = "净资产", Previous = Money.Format(report.Previous!.Net),
                Current = Money.Format(report.Current.Net), Impact = SignedBalance(delta) });
        var comparison = Ui.Table(impacts, ("类别", "Category", 0), (report.PreviousDate, "Previous", 190),
            (report.Date, "Current", 190), ("对净资产的影响", "Impact", 200));
        FormatReviewTable(comparison, 1, 2, 3);
        comparison.CanUserSortColumns = false;
        void UpdateAction() => action.IsEnabled = table.SelectedItem is ReviewRow row && (family || row.Line.Pending);
        void Render()
        {
            body.Children.Clear();
            var comparing = mode.SelectedIndex == 2;
            search.Visibility = hint.Visibility = action.Visibility = comparing ? Visibility.Collapsed : Visibility.Visible;
            description.Text = comparing ? "负债减少会增加净资产。总览余额的变化不代表投资收益。"
                : "沿用估值已计入总览。上次有余额、本月缺少记录的项目可能未计入。清仓请登记零余额。";
            var query = search.Text.Trim();
            var visible = rows.Where(r => (mode.SelectedIndex != 0 || r.Line.Pending) && r.Matches(query)).ToArray();
            table.ItemsSource = visible;
            if (comparing && impacts.Count > 0) body.Children.Add(comparison);
            else if (!comparing && visible.Length > 0) body.Children.Add(table);
            else
            {
                var message = Ui.Text(comparing ? "有上月记录后即可对照净资产变化" :
                    query.Length > 0 ? "没有匹配的记录" : mode.SelectedIndex == 0 ? "没有待核对的余额" : "没有可比较的余额", 16, Ui.Muted);
                message.VerticalAlignment = VerticalAlignment.Center; message.HorizontalAlignment = HorizontalAlignment.Center;
                body.Children.Add(message);
            }
            UpdateAction();
        }
        mode.SelectionChanged += (_, _) => Render();
        search.TextChanged += (_, _) => Render();
        table.SelectionChanged += (_, _) => UpdateAction();
        window.PreviewKeyDown += (_, e) =>
        {
            if (e.Key == Key.Escape)
            {
                if (mode.SelectedIndex != 2 && search.Text.Length > 0) search.Clear(); else window.Close();
                e.Handled = true;
            }
            if (e.Key == Key.F && Keyboard.Modifiers == ModifierKeys.Control)
            {
                if (mode.SelectedIndex == 2) mode.SelectedIndex = 1;
                search.Focus(); search.SelectAll(); e.Handled = true;
            }
        };
        Render();
        return window;
    }
}
