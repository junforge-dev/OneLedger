using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using Microsoft.Win32;
using OneLedger.Core;

namespace OneLedger.Windows;

public partial class MainWindow : Window
{
    private readonly LedgerStore store;
    private Ledger Ledger => store.Ledger;
    private Guid owner;
    private string month = Day.Today[..7];
    private string page = "overview";
    private bool initialized;
    private string End => Day.Min(Day.MonthEnd(month), Day.Today);
    public MainWindow(LedgerStore store)
    {
        this.store = store; owner = store.Ledger.People[0].Id;
        InitializeComponent();
        var preference = System.IO.Path.Combine(store.Folder, "SelectedBook");
        if (System.IO.File.Exists(preference) && Guid.TryParse(System.IO.File.ReadAllText(preference), out var saved) && Ledger.People.Any(p => p.Id == saved)) owner = saved;
        BookPicker.ItemsSource = Ledger.People; BookPicker.SelectedValue = owner; MonthInput.Text = month;
        Navigation.SelectedIndex = 0; initialized = true; Refresh();
    }
    private void Navigation_Changed(object sender, SelectionChangedEventArgs e)
    {
        if (!initialized || Navigation.SelectedItem is not ListBoxItem item) return;
        page = (string)item.Tag; Ui.Safe(Refresh);
    }
    private void Book_Changed(object sender, SelectionChangedEventArgs e)
    {
        if (!initialized || BookPicker.SelectedValue is not Guid id) return;
        owner = id; Ui.Safe(() => { AtomicFile.Write(System.IO.Path.Combine(store.Folder, "SelectedBook"), System.Text.Encoding.UTF8.GetBytes(owner.ToString())); Refresh(); });
    }
    private void PreviousMonth_Click(object sender, RoutedEventArgs e) => SetMonth(Day.PreviousMonth(month));
    private void NextMonth_Click(object sender, RoutedEventArgs e) => SetMonth(Day.AddMonths(month + "-01", 1)[..7]);
    private void Today_Click(object sender, RoutedEventArgs e) => SetMonth(Day.Today[..7]);
    private void Month_Changed(object sender, RoutedEventArgs e) { if (initialized) SetMonth(MonthInput.Text); }
    private void Month_KeyDown(object sender, KeyEventArgs e) { if (e.Key == Key.Enter) SetMonth(MonthInput.Text); }
    private void SetMonth(string value)
    {
        if (!Day.Valid(value + "-01") || string.CompareOrdinal(value, "1900-01") < 0 || string.CompareOrdinal(value, Day.Today[..7]) > 0)
        { MonthInput.Text = month; Status.Text = "请选择 1900 年至本月之间的月份，格式 yyyy-MM。"; return; }
        month = value; MonthInput.Text = month; Ui.Safe(Refresh);
    }
    private void Settings_Click(object sender, RoutedEventArgs e) { page = "settings"; Navigation.SelectedItem = null; Refresh(); }
    private void AddBook_Click(object sender, RoutedEventArgs e) => EditBook(null);
    private void EditBook(Person? person)
    {
        var form = new FormDialog(this, person is null ? "新建账本" : "重命名账本");
        var name = form.Field("账本名称", person?.Name ?? "");
        form.OnSave(() =>
        {
            var value = name.Text.Trim(); var id = person?.Id ?? Guid.NewGuid();
            Check.That(value.Length > 0 && !Ledger.People.Any(p => p.Id != id && p.Name == value), "请输入不重复的账本名称");
            store.Update(l => { if (person is null) l.People.Add(new() { Id = id, Name = value }); else l.People.Single(p => p.Id == id).Name = value; });
            owner = id;
        });
        if (form.ShowDialog() == true) ReloadBooks();
    }
    private void ReloadBooks()
    {
        initialized = false; BookPicker.ItemsSource = Ledger.People;
        if (!Ledger.People.Any(p => p.Id == owner)) owner = Ledger.People[0].Id;
        BookPicker.SelectedValue = owner; initialized = true; Refresh();
    }
    private void Navigate(string target)
    {
        page = target; Navigation.SelectedItem = Navigation.Items.Cast<ListBoxItem>().FirstOrDefault(i => (string)i.Tag == target); Refresh();
    }
    private void Refresh()
    {
        PageContent.Children.Clear(); ScopeLabel.Text = page == "family" ? "家庭 · 全部账本" : Ledger.People.Single(p => p.Id == owner).Name;
        Status.Text = "本机存储 · 自动保存 · " + month;
        switch (page)
        {
            case "funds": AssetsPage(Kinds.Fund); break;
            case "accounts": AssetsPage(null); break;
            case "pension": AssetsPage(Kinds.Pension); break;
            case "lent": LoansPage(Kinds.Lent); break;
            case "borrowed": LoansPage(Kinds.Borrowed); break;
            case "monthly": MonthlyPage(); break;
            case "settings": SettingsPage(); break;
            default: OverviewPage(page == "family"); break;
        }
    }
    private void Heading(string title, string subtitle)
    {
        PageContent.Children.Add(new TextBlock { Text = title, FontSize = 28, FontWeight = FontWeights.SemiBold, Margin = new(0, 0, 0, 8) });
        var text = Ui.Text(subtitle, 13, Ui.Muted); text.Margin = new(0, 0, 0, 24); PageContent.Children.Add(text);
    }
    private void OverviewPage(bool family)
    {
        Heading(family ? "家庭总览" : "资产总览", month + " · 未登记的资产类别按账本沿用最近整组估值。负债余额不跨月沿用。");
        var scope = family ? (Guid?)null : owner; var review = Ledger.Review(scope, End); var totals = review.Current;
        var change = review.NetChange is { } net ? "较上月末 " + SignedBalance(net) : "暂无上月末余额";
        var reviewAction = review.PendingCount == 0 ? "余额核对" : $"待核对 {review.PendingCount} 项";
        var delta = Ui.Text(change, 14, Ui.Muted); delta.Margin = new(6, 0, 0, 0); delta.VerticalAlignment = VerticalAlignment.Center;
        PageContent.Children.Add(Ui.Card("所选月净资产", Ui.Text(Money.Format(totals.Net), 38, Ui.Accent), Ui.Text($"资产  {Money.Format(totals.Assets)}          负债  {Money.Format(totals.Debt)}", 14, Ui.Muted),
            Ui.Row(Ui.Button(reviewAction, () => OpenReview(family)), delta)));
        if (!family) PageContent.Children.Add(Ui.Row(Ui.Button("登记基金", () => EditAsset(Kinds.Fund), true), Ui.Button("登记现金", () => EditAsset(Kinds.Cash)), Ui.Button("导入基金截图", ImportScreenshots), Ui.Button("登记借贷", () => Navigate("lent"))));
        var slices = new[] { ("基金", totals.Funds), ("现金与存款", totals.Cash), ("养老金", totals.Pension), ("借出本金", totals.Lent), ("其他资产", totals.Other) };
        var composition = new StackPanel();
        foreach (var (label, value) in slices)
        {
            composition.Children.Add(Ui.Text(label + "     " + Money.Format(value)));
            composition.Children.Add(new ProgressBar { Value = totals.Assets == 0 ? 0 : value * 100d / totals.Assets, Maximum = 100, Height = 5, Foreground = Ui.Accent, Background = new SolidColorBrush(Color.FromRgb(240, 244, 241)), Margin = new(0, 0, 0, 16) });
        }
        PageContent.Children.Add(Ui.Card("资产构成", composition));
        var trend = Enumerable.Range(-11, 12).Select(offset => Day.AddMonths(month + "-01", offset)[..7]).Select(m => (m, Ledger.Totals(scope, Day.Min(Day.MonthEnd(m), Day.Today)).Net)).ToArray();
        PageContent.Children.Add(Ui.Card("近 12 个月净资产", new TrendChart(trend), Ui.Text("含沿用估值。悬停可查看月度金额。", 12, Ui.Muted)));
        if (family)
        {
            var rows = Ledger.People.Select(p => { var t = Ledger.Totals(p.Id, End); return new { p.Id, p.Name, Assets = Money.Format(t.Assets), Debt = Money.Format(t.Debt), Net = Money.Format(t.Net) }; }).ToArray();
            var table = Ui.Table(rows, ("账本", "Name", 0), ("资产", "Assets", 165), ("负债", "Debt", 165), ("净资产", "Net", 165));
            PageContent.Children.Add(Ui.Card("各账本资产", table));
        }
        else
        {
            var rows = Ledger.Loans.Where(l => l.Owner == owner && l.RecognizesPrincipal(End)).Select(l => new LoanSnapshot(l, End)).GroupBy(s => s.Loan.Person.Trim()).Select(g => new {
                Name = g.Key, Lent = Money.Format(g.Where(s => s.Loan.Direction == Kinds.Lent).Sum(s => s.Balance.Principal)),
                Interest = Money.Format(g.Where(s => s.Loan.Direction == Kinds.Lent).Sum(s => s.Balance.Interest)),
                Borrowed = Money.Format(g.Where(s => s.Loan.Direction == Kinds.Borrowed).Sum(s => s.Balance.Principal)),
                Payable = Money.Format(g.Where(s => s.Loan.Direction == Kinds.Borrowed).Sum(s => s.Balance.Interest)) }).ToArray();
            if (rows.Length > 0) PageContent.Children.Add(Ui.Card("往来余额", Ui.Table(rows, ("往来人", "Name", 0), ("借出本金", "Lent", 140), ("已产生未收利息", "Interest", 145), ("借入本金", "Borrowed", 140), ("待结利息", "Payable", 140))));
        }
    }
    private void MonthlyPage()
    {
        Heading("月度核算", "月度收益 = 期末余额 − 期初余额 − 净投入 + 分红 − 费用。资料不完整时保持未知。");
        foreach (var kind in new[] { Kinds.Fund, Kinds.Pension })
        {
            var report = Ledger.Month(month, owner, kind);
            PageContent.Children.Add(Ui.Card(kind, Ui.Text("月度收益   " + Money.Format(report.Profit), 26, Ui.Accent), Ui.Text($"资产 {Money.Format(report.Value)}     持仓本金 {Money.Format(report.Cost)}     持仓收益 {Money.Format(report.HoldingGain)}"), Ui.Text($"净投入 {Money.Format(report.NetIn)}     分红 {Money.Format(report.Dividends)}     费用 {Money.Format(report.Fees)}"), Ui.Text(report.Missing == 0 ? "本月记录已完整核对" : $"{report.Missing} 项待补齐期初、期末、在途金额或流水确认", 13, Ui.Muted)));
        }
        var records = Ledger.Assets.Where(a => a.Owner == owner && (a.Kind == Kinds.Fund || a.Kind == Kinds.Pension)).Select(a => new AssetItem(a, Ledger.InMonth(a.Id, month), Ledger.Confirmations.Any(c => c.Asset == a.Id && c.Month == month))).ToArray();
        var table = AssetTable(records);
        PageContent.Children.Add(Ui.Card("逐项核对", table, Ui.Row(Ui.Button("查看记录与流水", () => AssetDetails(Ui.Selected<AssetItem>(table).Asset)), Ui.Button("确认本月流水完整", () =>
        {
            var item = Ui.Selected<AssetItem>(table);
            if (!Ui.Confirm(this, $"确认“{item.Name}”在 {month} 的资金进出已全部登记（包括没有发生流水）？")) return;
            store.Update(l => { l.Confirmations.RemoveAll(c => c.Asset == item.Asset.Id && c.Month == month); l.Confirmations.Add(new() { Asset = item.Asset.Id, Month = month }); }); Refresh();
        }))));
    }
    private void SettingsPage()
    {
        Heading("设置与备份", "账本和原图保存在这台电脑，可通过 .oneledger 文件迁移到 Mac。");
        PageContent.Children.Add(Ui.Card("完整备份", Ui.Text("备份包含全部账本、原图、借贷和养老金记录。恢复前会自动保存当前数据的安全备份。", 13, Ui.Muted), Ui.Row(Ui.Button("导出备份", ExportBackup, true), Ui.Button("从备份恢复", RestoreBackup))));
        PageContent.Children.Add(Ui.Card("账本", Ui.Text(Ledger.People.Single(p => p.Id == owner).Name, 18), Ui.Row(Ui.Button("重命名当前账本", () => EditBook(Ledger.People.Single(p => p.Id == owner))), Ui.Button("新建账本", () => EditBook(null)))));
        PageContent.Children.Add(Ui.Card("基金分类", Ui.Text(string.Join(" · ", Ledger.Categories), 13, Ui.Muted), Ui.Button("管理分类", EditCategories)));
        PageContent.Children.Add(Ui.Card("数据目录", Ui.Text(store.Folder, 13, Ui.Muted), Ui.Button("打开数据目录", () => System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(store.Folder) { UseShellExecute = true }))));
        PageContent.Children.Add(Ui.Card("关于 OneLedger", Ui.Text("Windows 原生版 1.3.0 · 截图核对 · 自动保存"), Ui.Text("便携版可对照原图手工核对；MSIX 安装版支持 Windows 本地 OCR。", 13, Ui.Muted), Ui.Text("借入和借出沿用 Mac 默认规则：有日期的期次过期后默认已还 / 已收，人工收付优先；随借随还本金不会自动结清。借出未收可标记未收或延期。", 13, Ui.Muted)));
    }
    private void ExportBackup()
    {
        var dialog = new SaveFileDialog { Filter = "OneLedger 备份|*.oneledger", FileName = "OneLedger-" + Day.Today + ".oneledger" };
        if (dialog.ShowDialog(this) == true) { store.Capture().Write(dialog.FileName); Status.Text = "已导出完整备份：" + dialog.FileName; }
    }
    private void RestoreBackup()
    {
        var dialog = new OpenFileDialog { Filter = "OneLedger 备份|*.oneledger" };
        if (dialog.ShowDialog(this) != true) return;
        var backup = LedgerBackup.Read(dialog.FileName);
        if (!Ui.Confirm(this, $"将恢复 {backup.Ledger.People.Count} 个账本、{backup.Ledger.Assets.Count} 项资产、{backup.Ledger.Loans.Count} 笔借贷。\n当前数据会先保存为安全备份，然后替换为所选备份。继续？")) return;
        var safety = store.Restore(backup); ReloadBooks(); Status.Text = "已恢复；原账本安全备份：" + safety;
    }
    private void EditCategories()
    {
        var form = new FormDialog(this, "管理基金分类");
        var names = form.Field("每行一个分类；已有持仓的分类不能删除", string.Join("\n", Ledger.Categories), true);
        form.OnSave(() =>
        {
            var values = names.Text.Split('\n').Select(s => s.Trim()).Where(s => s.Length > 0).ToList();
            Check.That(Ledger.Assets.Where(a => a.Kind == Kinds.Fund).All(a => values.Contains(a.Category)) && values.Contains("待分类"), "请保留已有持仓使用的分类和“待分类”");
            store.Update(l => l.Categories = values);
        });
        if (form.ShowDialog() == true) Refresh();
    }
    private void VerifyFullScreenButton()
    {
        var previous = (page, owner, month, MonthInput.Text, PageContent.Children[0]);
        var state = WindowState;
        FullScreenButton.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        UpdateLayout();
        Check.That(WindowStyle == WindowStyle.None && beforeFullScreen != null && !Topmost, "全屏按钮未进入全屏");
        Check.That((page, owner, month, MonthInput.Text, PageContent.Children[0]) == previous, "全屏改变了账本、月份或当前页面");
        FullScreenButton.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        UpdateLayout();
        Check.That(beforeFullScreen == null && WindowState == state && WindowStyle != WindowStyle.None, "全屏按钮未恢复窗口");
        Check.That((page, owner, month, MonthInput.Text, PageContent.Children[0]) == previous, "退出全屏改变了账本、月份或当前页面");
    }

    public void SmokeTest(bool populated = false)
    {
        if (populated) { owner = Ledger.People[0].Id; month = "2026-08"; MonthInput.Text = month; ReloadBooks(); }
        foreach (var target in new[] { "overview", "funds", "accounts", "pension", "lent", "borrowed", "monthly", "family", "settings" })
        {
            Navigate(target); UpdateLayout();
            if (target == "overview") VerifyFullScreenButton();
            var bitmap = new System.Windows.Media.Imaging.RenderTargetBitmap((int)ActualWidth, (int)ActualHeight, 96, 96, PixelFormats.Pbgra32);
            bitmap.Render(this);
            var encoder = new System.Windows.Media.Imaging.PngBitmapEncoder(); encoder.Frames.Add(System.Windows.Media.Imaging.BitmapFrame.Create(bitmap));
            using var output = File.Create(Path.Combine(store.Folder, $"smoke-{(populated ? "populated" : "empty")}-{target}.png")); encoder.Save(output);
            if (target is not ("overview" or "family")) continue;
            var family = target == "family";
            var report = Ledger.Review(family ? null : owner, populated ? "2026-09-30" : End);
            foreach (var changes in new[] { false, true })
            {
                var review = ReviewWindow(report, family, _ => { }, changes);
                review.Show();
                review.Dispatcher.Invoke(() => { }, System.Windows.Threading.DispatcherPriority.ApplicationIdle);
                review.UpdateLayout();
                var content = (FrameworkElement)review.Content;
                var frame = new System.Windows.Media.Imaging.RenderTargetBitmap((int)content.ActualWidth, (int)content.ActualHeight, 96, 96, PixelFormats.Pbgra32);
                frame.Render(content);
                var png = new System.Windows.Media.Imaging.PngBitmapEncoder();
                png.Frames.Add(System.Windows.Media.Imaging.BitmapFrame.Create(frame));
                using var stream = File.Create(Path.Combine(store.Folder, $"smoke-{(populated ? "populated" : "empty")}-{target}-{(changes ? "changes" : "review")}.png"));
                png.Save(stream); review.Close();
            }
        }
    }
}
