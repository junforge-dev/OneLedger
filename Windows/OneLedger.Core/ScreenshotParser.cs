namespace OneLedger.Core;

public sealed record OcrBox(string Text, double X, double Y, double Width, double Height)
{
    public double MidY => Y + Height / 2;
}
public sealed class ImportRow
{
    public bool Include { get; set; } = true;
    public string Name { get; set; } = "";
    public string Code { get; set; } = "";
    public string Category { get; set; } = "待分类";
    public string Value { get; set; } = "";
    public string Cost { get; set; } = "";
    public string Gain { get; set; } = "";
    public string Pending { get; set; } = "";
}
public static class ScreenshotParser
{
    public static long? Number(string text)
    {
        var value = text.Trim().Replace(" ", "").TrimEnd('>', '〉', '元', '¥', '￥');
        var parts = value.Split('.');
        if (parts.Length > 2 && parts[^1].Length == 2 && parts.Skip(1).SkipLast(1).All(p => p.Length == 3)) value = string.Concat(parts.SkipLast(1)) + "." + parts[^1];
        try { return Money.Parse(value); } catch (InvalidDataException) { return null; }
    }
    public static string Category(string name)
    {
        var rules = new (string Category, string[] Words)[] {
            ("医疗", ["生物科技", "医疗", "医药"]), ("纳斯达克", ["纳斯达克", "纳指"]), ("消费", ["白酒", "消费"]), ("新能源", ["新能源"]),
            ("科技", ["科技", "互联网", "数字经济", "专精特新"]), ("债券", ["债", "纯债"]), ("海外", ["标普", "全球", "海外", "美国", "恒生", "日经"])
        };
        return rules.FirstOrDefault(r => r.Words.Any(name.Contains)).Category ?? "待分类";
    }
    public static string Platform(IEnumerable<OcrBox> boxes)
    {
        var header = string.Join(" ", boxes.Where(b => b.Y < .28).Select(b => b.Text));
        if (header.Contains("京东")) return "京东金融";
        if (header.Contains("支付宝") || header.Contains("蚂蚁财富")) return "支付宝";
        if (header.Contains("微信") || header.Contains("理财通")) return "微信";
        if (header.Contains("招商银行") || header.Contains("招行")) return "招行";
        return "";
    }
    public static List<ImportRow> Parse(IReadOnlyList<OcrBox> boxes)
    {
        var anchors = boxes.Where(b => b.Y > .24 && b.Y < .92 && b.X > .44 && b.X < .7 && !b.Text.StartsWith('+') && !b.Text.StartsWith('-') && !b.Text.Contains('%') && Number(b.Text) is >= 0 && boxes.Any(g => g.X > .7 && Math.Abs(g.MidY - b.MidY) < .014 && Number(g.Text) is not null)).OrderBy(b => b.Y).ToArray();
        var result = new List<ImportRow>();
        for (var i = 0; i < anchors.Length; i++)
        {
            var anchor = anchors[i]; var end = i + 1 < anchors.Length ? anchors[i + 1].Y : .92;
            var name = string.Concat(boxes.Where(b => b.X < .45 && b.Y >= anchor.Y - .009 && b.Y < Math.Min(anchor.Y + .05, end - .008) && !new[] { "交易", "金选", "持仓盈利", "市场解读", "产品提醒", "大家", "今日", "近1", "近 1" }.Any(b.Text.Contains)).OrderBy(b => b.Y).ThenBy(b => b.X).Select(b => b.Text)).Replace('（', '(').Replace('）', ')').Replace("QDIl", "QDII").Replace("QDll", "QDII");
            if (string.IsNullOrWhiteSpace(name)) continue;
            var gain = boxes.Where(b => b.X > .7 && Math.Abs(b.MidY - anchor.MidY) < .014 && !b.Text.Contains('%')).OrderBy(b => Math.Abs(b.MidY - anchor.MidY)).Select(b => Number(b.Text)).FirstOrDefault();
            result.Add(new() { Name = name, Category = Category(name), Value = Money.Input(Number(anchor.Text)), Gain = Money.Input(gain) });
        }
        // Unrecognized layouts remain empty for manual review, never guess summary totals as holdings.
        return result;
    }
}
