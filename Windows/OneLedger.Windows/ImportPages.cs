using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Data;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Microsoft.Win32;
using OneLedger.Core;

namespace OneLedger.Windows;

public partial class MainWindow
{
    private string DraftPath => Path.Combine(store.Folder, "ImportDrafts", owner + "-" + month + ".json");
    private void AddScreenshotPanel()
    {
        var rows = Ledger.Screenshots(owner, month).ToArray();
        var table = Ui.Table(rows, ("日期", "Date", 115), ("平台 / 账户", "Account", 145), ("备注", "Note", 0));
        table.SelectionMode = DataGridSelectionMode.Extended;
        var actions = Ui.Row(Ui.Button("预览原图", () => PreviewImage(store.SourcePath(Ui.Selected<AssetScreenshot>(table).Source))), Ui.Button("编辑备注", () =>
        {
            var image = Ui.Selected<AssetScreenshot>(table); var form = new FormDialog(this, "截图备注"); var note = form.Field("备注", image.Note, true);
            form.OnSave(() => store.Update(l => { l.AssetScreenshots ??= []; l.AssetScreenshots.RemoveAll(s => s.Key == image.Key); var copy = LedgerJson.Clone(image); copy.Note = note.Text; l.AssetScreenshots.Add(copy); }));
            if (form.ShowDialog() == true) Refresh();
        }), Ui.Button("删除选中截图", () =>
        {
            var selected = table.SelectedItems.Cast<AssetScreenshot>().ToArray(); Check.That(selected.Length > 0, "请先选择截图");
            if (!Ui.Confirm(this, $"删除 {selected.Length} 张截图在本月的记录，以及仍由它们提供的持仓金额？其他月份和借贷附件会保留。")) return;
            store.Update(l => { foreach (var image in selected) l.RemoveScreenshot(image); }); Refresh();
        }));
        if (File.Exists(DraftPath)) actions.Children.Add(Ui.Button("继续核对草稿", ResumeDraft, true));
        actions.Children.Add(Ui.Button("粘贴截图", PasteScreenshot));
        PageContent.Children.Add(Ui.Card("本月截图 · " + rows.Length + " 张", table, actions));
    }
    private void PreviewImage(string path)
    {
        var bitmap = ImageImport.Bitmap(File.ReadAllBytes(path));
        var window = new Window { Owner = this, Title = "原图预览", Width = 900, Height = 800, WindowStartupLocation = WindowStartupLocation.CenterOwner };
        window.SourceInitialized += WindowPlacement.FitOnOpen;
        var image = new Image { Source = bitmap, Width = Math.Min(820, bitmap.PixelWidth), Stretch = Stretch.Uniform, HorizontalAlignment = HorizontalAlignment.Center };
        var zoom = new Slider { Minimum = .25, Maximum = 3, Value = 1, Width = 220, Margin = new(12), ToolTip = "缩放" };
        var baseWidth = image.Width; zoom.ValueChanged += (_, _) => image.Width = baseWidth * zoom.Value;
        var dock = new DockPanel(); DockPanel.SetDock(zoom, Dock.Bottom); dock.Children.Add(zoom);
        dock.Children.Add(new ScrollViewer { Content = image, HorizontalScrollBarVisibility = ScrollBarVisibility.Auto, VerticalScrollBarVisibility = ScrollBarVisibility.Auto }); window.Content = dock; window.ShowDialog();
    }
    private async void ImportScreenshots()
    {
        try
        {
            var picker = new OpenFileDialog { Filter = "图片|*.png;*.jpg;*.jpeg;*.bmp", Multiselect = true };
            if (picker.ShowDialog(this) != true) return;
            Check.That(picker.FileNames.Length <= 20 && picker.FileNames.Sum(p => new FileInfo(p).Length) <= 120_000_000, "每批最多 20 张图片，合计不超过 120 MB");
            var images = picker.FileNames.Select(ImageImport.Read).GroupBy(i => i.Source.Id).Select(g => g.First()).ToList();
            await RecognizeImages(images);
        }
        catch (Exception error) { MessageBox.Show(this, error.Message, "截图导入未完成", MessageBoxButton.OK, MessageBoxImage.Warning); }
    }
    private async void PasteScreenshot()
    {
        try
        {
            Check.That(Clipboard.ContainsImage(), "剪贴板中没有图片");
            var bitmap = Clipboard.GetImage()!; var encoder = new PngBitmapEncoder(); encoder.Frames.Add(BitmapFrame.Create(bitmap));
            using var buffer = new MemoryStream(); encoder.Save(buffer); var bytes = buffer.ToArray();
            Check.That(bytes.Length <= 30_000_000, "截图不能超过 30 MB");
            var hash = LedgerBackup.Hash(bytes);
            await RecognizeImages([new() { Bytes = bytes, DisplayName = "剪贴板截图.png", Source = new() { Id = hash, File = hash + ".png" } }]);
        }
        catch (Exception error) { MessageBox.Show(this, error.Message, "粘贴未完成", MessageBoxButton.OK, MessageBoxImage.Warning); }
    }
    private async Task RecognizeImages(List<ImportImage> images)
    {
        // Do not replace a saved review when another batch is selected.
        var saved = ReadDraft(); var unique = images.Where(i => !saved.Any(s => s.Source.Id == i.Source.Id)).ToList();
        IsEnabled = false;
        try
        {
            for (var i = 0; i < unique.Count; i++)
            {
                var image = unique[i]; image.Date = End; Status.Text = $"正在本机识别第 {i + 1} / {unique.Count} 张图片…";
                try { await ImageImport.Recognize(image); }
                catch (Exception error) { image.Note = "识别未完成，可手工录入：" + error.Message; }
                saved.Add(image);
            }
        }
        finally { IsEnabled = true; Status.Text = "识别完成，请逐张核对"; }
        Directory.CreateDirectory(Path.GetDirectoryName(DraftPath)!);
        AtomicFile.Write(DraftPath, JsonSerializer.SerializeToUtf8Bytes(saved, LedgerJson.Options));
        ReviewImages(saved);
    }
    private List<ImportImage> ReadDraft()
    {
        if (!File.Exists(DraftPath)) return [];
        Check.That(new FileInfo(DraftPath).Length <= 500_000_000, "草稿过大，请先在数据目录中检查");
        var images = JsonSerializer.Deserialize<List<ImportImage>>(File.ReadAllBytes(DraftPath), LedgerJson.Options) ?? [];
        Check.That(images.All(i => i.Source is not null && i.Bytes is not null && LedgerBackup.Hash(i.Bytes) == i.Source.Id), "草稿原图校验失败");
        return images;
    }
    private void ResumeDraft() => ReviewImages(ReadDraft());
    private void ReviewImages(List<ImportImage> images)
    {
        Check.That(images.Count > 0, "没有待核对的截图");
        var draftPath = DraftPath; var importOwner = owner; var importMonth = month;
        var window = new Window { Owner = this, Title = "基金截图核对 · " + month, Width = 1180, Height = 840, MinWidth = 950, MinHeight = 650, WindowStartupLocation = WindowStartupLocation.CenterOwner };
        window.SourceInitialized += WindowPlacement.FitOnOpen;
        var dock = new DockPanel { Margin = new(22) };
        var heading = Ui.Text("逐张核对原图、平台、日期和金额", 23); DockPanel.SetDock(heading, Dock.Top); dock.Children.Add(heading);
        var hint = Ui.Text("识别结果不会自动入账。不同原图的同一基金将累计；同一原图重复核对会更新该图的金额。", 13, Ui.Muted); DockPanel.SetDock(hint, Dock.Top); dock.Children.Add(hint);
        var error = Ui.Text("", 13, Brushes.Firebrick);
        var footer = new StackPanel(); footer.Children.Add(error); DockPanel.SetDock(footer, Dock.Bottom); dock.Children.Add(footer);
        var picker = new ComboBox { ItemsSource = images, DisplayMemberPath = "DisplayName", Margin = new(0, 4, 0, 16) }; DockPanel.SetDock(picker, Dock.Top); dock.Children.Add(picker);
        var columns = new Grid(); columns.ColumnDefinitions.Add(new() { Width = new(340) }); columns.ColumnDefinitions.Add(new() { Width = new(20) }); columns.ColumnDefinitions.Add(new() { Width = new(1, GridUnitType.Star) }); dock.Children.Add(columns);
        var preview = new Image { Stretch = Stretch.Uniform, VerticalAlignment = VerticalAlignment.Top };
        var previewScroll = new ScrollViewer { Content = preview, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
        columns.Children.Add(previewScroll);
        var review = new StackPanel(); Grid.SetColumn(review, 2); columns.Children.Add(new ScrollViewer { Content = review, VerticalScrollBarVisibility = ScrollBarVisibility.Auto }.InColumn(2));
        TextBox Field(string label) { review.Children.Add(Ui.Text(label, 12, Ui.Muted)); var box = new TextBox { Margin = new(0, 0, 0, 10) }; review.Children.Add(box); return box; }
        var account = Field("平台 / 账户（必填）"); var date = Field("估值日期（yyyy-MM-dd，必须在所选月份）"); var note = Field("备注");
        var grid = new DataGrid { AutoGenerateColumns = false, IsReadOnly = false, CanUserAddRows = false, MaxHeight = 250, MinHeight = 120, SelectionMode = DataGridSelectionMode.Single };
        grid.Columns.Add(new DataGridCheckBoxColumn { Header = "入账", Binding = new Binding("Include") { UpdateSourceTrigger = UpdateSourceTrigger.PropertyChanged }, Width = 48 });
        foreach (var (label, path, width) in new[] { ("名称", "Name", 175), ("代码", "Code", 85), ("分类", "Category", 90), ("金额", "Value", 100), ("收益", "Gain", 95), ("本金", "Cost", 95), ("买入中", "Pending", 95) })
            grid.Columns.Add(new DataGridTextColumn { Header = label, Binding = new Binding(path) { UpdateSourceTrigger = UpdateSourceTrigger.PropertyChanged }, Width = width });
        review.Children.Add(grid);
        var reviewed = new CheckBox { Content = "已逐项核对这张原图的名称、金额、日期和平台", Margin = new(0, 16, 0, 14) };
        ImportImage? current = null; bool switching = false; bool committed = false;
        void ReadFields()
        {
            grid.CommitEdit(DataGridEditingUnit.Cell, true); grid.CommitEdit(DataGridEditingUnit.Row, true);
            if (current is null) return; current.Account = account.Text.Trim(); current.Date = date.Text.Trim(); current.Note = note.Text; current.Reviewed = reviewed.IsChecked == true;
        }
        void SaveDraft() { ReadFields(); Directory.CreateDirectory(Path.GetDirectoryName(draftPath)!); AtomicFile.Write(draftPath, JsonSerializer.SerializeToUtf8Bytes(images, LedgerJson.Options)); }
        review.Children.Add(Ui.Row(Ui.Button("＋ 添加条目", () => { if (current is null) return; current.Rows.Add(new()); grid.ItemsSource = null; grid.ItemsSource = current.Rows; reviewed.IsChecked = false; }), Ui.Button("删除选中条目", () => { if (current is null) return; current.Rows.Remove(Ui.Selected<ImportRow>(grid)); grid.ItemsSource = null; grid.ItemsSource = current.Rows; reviewed.IsChecked = false; })));
        review.Children.Add(reviewed);
        var raw = new TextBox { IsReadOnly = true, AcceptsReturn = true, TextWrapping = TextWrapping.Wrap, Height = 135, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
        review.Children.Add(new Expander { Header = "识别原文", Content = raw });
        foreach (var box in new[] { account, date, note }) box.TextChanged += (_, _) => { if (!switching) reviewed.IsChecked = false; };
        grid.CellEditEnding += (_, _) => { if (!switching) reviewed.IsChecked = false; };
        picker.SelectionChanged += (_, _) =>
        {
            ReadFields(); switching = true; current = (ImportImage?)picker.SelectedItem;
            if (current is not null) { account.Text = current.Account; date.Text = current.Date; note.Text = current.Note; raw.Text = current.Source.RawText; grid.ItemsSource = current.Rows; preview.Source = ImageImport.Bitmap(current.Bytes); reviewed.IsChecked = current.Reviewed; }
            switching = false;
        };
        footer.Children.Add(Ui.Row(Ui.Button("保存草稿并关闭", () => { SaveDraft(); window.Close(); }), Ui.Button("预览变化并入账", () =>
        {
            try
            {
                SaveDraft();
                Check.That(images.All(i => i.Reviewed), "请逐张勾选“已逐项核对”后再入账");
                Check.That(images.SelectMany(i => i.Rows).Any(r => r.Include), "请至少选择一条入账记录");
                var files = new Dictionary<string, byte[]>();
                void Apply(Ledger ledger)
                {
                    var seen = new HashSet<string>();
                    foreach (var image in images)
                    {
                        Check.That(!string.IsNullOrWhiteSpace(image.Account) && Day.Valid(image.Date) && image.Date[..7] == importMonth && string.CompareOrdinal(image.Date, Day.Today) <= 0, "请填写平台和所选月份内的有效日期");
                        var included = image.Rows.Where(r => r.Include).ToArray(); if (included.Length == 0) continue;
                        var source = ledger.Sources.FirstOrDefault(s => s.Id == image.Source.Id) ?? LedgerJson.Clone(image.Source);
                        if (!ledger.Sources.Any(s => s.Id == source.Id)) ledger.Sources.Add(source);
                        files[source.File] = image.Bytes;
                        ledger.AssetScreenshots ??= []; ledger.AssetScreenshots.RemoveAll(s => s.Owner == importOwner && s.Month == importMonth && s.Source == source.Id);
                        ledger.AssetScreenshots.Add(new() { Owner = importOwner, Month = importMonth, Date = image.Date, Source = source.Id, Account = image.Account, Note = image.Note });
                        foreach (var row in included)
                        {
                            var asset = new Asset { Owner = importOwner, Account = image.Account, Kind = Kinds.Fund, Name = row.Name.Trim(), Code = row.Code.Trim(), Category = row.Category.Trim() };
                            Check.That(asset.Name.Length > 0 && ledger.Categories.Contains(asset.Category), "请填写基金名称并使用已存在的投资分类");
                            var matched = ledger.MatchingAsset(asset);
                            if (matched is null) ledger.Assets.Add(asset); else asset.Id = matched.Id;
                            var key = asset.Id + "|" + source.Id;
                            Check.That(seen.Add(key), "同一原图出现重复基金，请合并或删除重复条目");
                            ledger.ApplyScreenshot(asset, new() { Source = source.Id, Date = image.Date, Value = Money.Parse(row.Value), Cost = Money.Optional(row.Cost), Gain = Money.Optional(row.Gain), Pending = Money.Optional(row.Pending) });
                        }
                    }
                }
                var next = LedgerJson.Clone(Ledger); Apply(next); next.Validate();
                var changed = next.Assets.Where(a => a.Owner == importOwner && a.Kind == Kinds.Fund).Select(a => new { Asset = a, Before = Ledger.InMonth(a.Id, importMonth), After = next.InMonth(a.Id, importMonth) }).Where(r => r.After is not null && JsonSerializer.Serialize(r.Before, LedgerJson.Options) != JsonSerializer.Serialize(r.After, LedgerJson.Options)).ToArray();
                var summary = string.Join("\n", changed.Select(r => r.Asset.Name + "：" + Money.Format(r.Before?.Value) + " → " + Money.Format(r.After?.Value)));
                if (summary.Length == 0) summary = "持仓金额没有变化；原图与备注将保存。";
                if (!Ui.Confirm(window, summary + "\n\n不同原图金额会累计；若多张图片是同一账户的重复页面，请先取消重复条目。确认入账？")) return;
                store.Update(Apply, files); committed = true; if (File.Exists(draftPath)) File.Delete(draftPath); window.Close(); Refresh();
            }
            catch (Exception ex) { error.Text = ex.Message; }
        }, true)));
        window.Content = dock; picker.SelectedIndex = 0;
        window.Closing += (_, e) => { if (committed) return; try { SaveDraft(); } catch (Exception ex) { error.Text = "草稿保存失败：" + ex.Message; e.Cancel = true; } };
        window.ShowDialog(); Refresh();
    }
}
internal static class GridPlacement
{
    public static T InColumn<T>(this T control, int column) where T : UIElement { Grid.SetColumn(control, column); return control; }
}
