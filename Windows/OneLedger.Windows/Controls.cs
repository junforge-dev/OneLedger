using System.Collections;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Data;
using System.Windows.Media;
using OneLedger.Core;

namespace OneLedger.Windows;

internal static class Ui
{
    public static readonly Brush Muted = new SolidColorBrush(Color.FromRgb(116, 129, 125));
    public static readonly Brush Accent = new SolidColorBrush(Color.FromRgb(36, 123, 102));
    public static TextBlock Text(string text, double size = 13, Brush? color = null) => new() { Text = text, FontSize = size, Foreground = color ?? Brushes.DarkSlateGray, TextWrapping = TextWrapping.Wrap, Margin = new(0, 0, 0, 8) };
    public static Button Button(string text, Action action, bool primary = false)
    {
        var button = new Button { Content = text };
        if (primary) button.Style = (Style)Application.Current.FindResource("Primary");
        button.Click += (_, _) => Safe(action); return button;
    }
    public static void Safe(Action action)
    {
        try { action(); }
        catch (Exception error) { MessageBox.Show(error.Message, "操作未完成", MessageBoxButton.OK, MessageBoxImage.Warning); }
    }
    public static StackPanel Row(params UIElement[] children)
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal, Margin = new(0, 6, 0, 14) };
        foreach (var child in children) row.Children.Add(child); return row;
    }
    public static Border Card(string title, params UIElement[] children)
    {
        var panel = new StackPanel(); panel.Children.Add(new TextBlock { Text = title, FontWeight = FontWeights.SemiBold, FontSize = 15, Margin = new(0, 0, 0, 16) });
        foreach (var child in children) panel.Children.Add(child);
        return new Border { Background = Brushes.White, BorderBrush = new SolidColorBrush(Color.FromRgb(227, 233, 228)), BorderThickness = new(1), CornerRadius = new(12), Padding = new(20), Margin = new(0, 0, 0, 20), Child = panel };
    }
    public static DataGrid Table(IEnumerable rows, params (string Label, string Path, double Width)[] columns)
    {
        var table = new DataGrid { ItemsSource = rows, MaxHeight = 470, MinHeight = 85, Margin = new(0, 4, 0, 8), EnableRowVirtualization = true };
        foreach (var (label, path, width) in columns) table.Columns.Add(new DataGridTextColumn { Header = label, Binding = new Binding(path), Width = width == 0 ? new DataGridLength(1, DataGridLengthUnitType.Star) : new DataGridLength(width), MinWidth = 70 });
        return table;
    }
    public static bool Confirm(Window owner, string message) => MessageBox.Show(owner, message, "请确认", MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No) == MessageBoxResult.Yes;
    public static T Selected<T>(DataGrid table) where T : class => table.SelectedItem as T ?? throw new InvalidDataException("请先选择一条记录。");
}

internal sealed class FormDialog : Window
{
    private readonly StackPanel fields = new() { Margin = new(24) };
    private readonly TextBlock error = Ui.Text("", 13, Brushes.Firebrick);
    public FormDialog(Window owner, string title, string save = "保存")
    {
        Owner = Application.Current.Windows.OfType<Window>().LastOrDefault(w => w.IsActive) ?? owner; Title = title; Width = 560; Height = 660; MinHeight = 360;
        WindowStartupLocation = WindowStartupLocation.CenterOwner; ResizeMode = ResizeMode.CanResize;
        SourceInitialized += WindowPlacement.FitOnOpen;
        var dock = new DockPanel();
        var buttons = Ui.Row(Ui.Button("取消", Close), Ui.Button(save, () => Submit?.Invoke(), true)); buttons.HorizontalAlignment = HorizontalAlignment.Right; buttons.Margin = new(24, 12, 24, 20);
        DockPanel.SetDock(buttons, Dock.Bottom); dock.Children.Add(buttons);
        error.Margin = new(24, 0, 24, 0); DockPanel.SetDock(error, Dock.Bottom); dock.Children.Add(error);
        dock.Children.Add(new ScrollViewer { Content = fields, VerticalScrollBarVisibility = ScrollBarVisibility.Auto }); Content = dock;
    }
    public Action? Submit { get; private set; }
    public void OnSave(Action action) => Submit = () => { try { action(); DialogResult = true; } catch (Exception ex) { error.Text = ex.Message; } };
    public void Add(UIElement control) => fields.Children.Add(control);
    public TextBox Field(string label, string value = "", bool multiline = false)
    {
        Add(Ui.Text(label, 12, Ui.Muted));
        var box = new TextBox { Text = value, Margin = new(0, 0, 0, 16), AcceptsReturn = multiline, TextWrapping = multiline ? TextWrapping.Wrap : TextWrapping.NoWrap, MinHeight = multiline ? 80 : 36 };
        Add(box); return box;
    }
    public ComboBox Choice(string label, IEnumerable<string> options, string selected)
    {
        Add(Ui.Text(label, 12, Ui.Muted)); var box = new ComboBox { ItemsSource = options.ToArray(), SelectedItem = selected, Margin = new(0, 0, 0, 16) }; Add(box); return box;
    }
    public CheckBox Toggle(string label, bool value = false)
    {
        var box = new CheckBox { Content = label, IsChecked = value, Margin = new(0, 4, 0, 16) }; Add(box); return box;
    }
    public DatePicker Date(string label, string value)
    {
        Add(Ui.Text(label, 12, Ui.Muted)); var box = new DatePicker { SelectedDate = Day.Parse(value).ToDateTime(TimeOnly.MinValue), Margin = new(0, 0, 0, 16) }; Add(box); return box;
    }
    public static string DateText(DatePicker picker) => picker.SelectedDate?.ToString("yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture) ?? throw new InvalidDataException("请选择有效日期");
}
