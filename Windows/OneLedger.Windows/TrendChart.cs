using System.Globalization;
using System.Windows;
using System.Windows.Media;
using OneLedger.Core;

namespace OneLedger.Windows;

internal sealed class TrendChart : FrameworkElement
{
    private readonly (string Month, long Value)[] values;
    public TrendChart((string Month, long Value)[] values)
    {
        this.values = values; Height = 180; MinWidth = 250;
        MouseMove += (_, e) => { var index = Math.Clamp((int)Math.Round((e.GetPosition(this).X - 10) / Math.Max(1, ActualWidth - 20) * (values.Length - 1)), 0, values.Length - 1); ToolTip = values[index].Month + " · " + Money.Format(values[index].Value); };
    }
    protected override void OnRender(DrawingContext dc)
    {
        base.OnRender(dc); dc.DrawRectangle(Brushes.Transparent, null, new Rect(RenderSize));
        var min = Math.Min(0, values.Min(v => v.Value)); var max = Math.Max(1, values.Max(v => v.Value)); var span = (double)max - min;
        for (var i = 0; i < 4; i++) dc.DrawLine(new Pen(new SolidColorBrush(Color.FromRgb(233, 239, 234)), 1), new(10, 12 + i * 44), new(ActualWidth - 10, 12 + i * 44));
        Point Position(int i) => new(10 + i * Math.Max(1, ActualWidth - 20) / (values.Length - 1), 144 - (values[i].Value - (double)min) / span * 126);
        var geometry = new StreamGeometry();
        using (var ctx = geometry.Open()) { ctx.BeginFigure(Position(0), false, false); for (var i = 1; i < values.Length; i++) ctx.LineTo(Position(i), true, false); }
        dc.DrawGeometry(null, new Pen(Ui.Accent, 2.5), geometry);
        for (var i = 0; i < values.Length; i++)
        {
            dc.DrawEllipse(Brushes.White, new Pen(Ui.Accent, 2), Position(i), 3, 3);
            if (i % 3 == 0 || i == values.Length - 1)
            {
                var label = new FormattedText(values[i].Month[2..], CultureInfo.InvariantCulture, FlowDirection.LeftToRight, new Typeface("Segoe UI"), 11, Ui.Muted, VisualTreeHelper.GetDpi(this).PixelsPerDip);
                dc.DrawText(label, new(Math.Clamp(Position(i).X - label.Width / 2, 0, Math.Max(0, ActualWidth - label.Width)), 158));
            }
        }
    }
}
