using System.Globalization;
using System.Text.RegularExpressions;

namespace OneLedger.Core;

public static class Money
{
    public const long Limit = 100_000_000_000_000;
    public static long Parse(string input)
    {
        var text = input.Replace(",", "").Replace("，", "").Replace("¥", "").Replace("￥", "").Replace('−', '-').Trim();
        if (!Regex.IsMatch(text, @"^[+-]?[0-9]+(?:\.[0-9]{1,2})?$") || !decimal.TryParse(text, NumberStyles.AllowLeadingSign | NumberStyles.AllowDecimalPoint, CultureInfo.InvariantCulture, out var amount) || Math.Abs(amount) > Limit / 100)
            throw new InvalidDataException("请输入有效金额，最多保留两位小数。");
        return checked((long)(amount * 100));
    }
    public static long? Optional(string input) => string.IsNullOrWhiteSpace(input) ? null : Parse(input);
    public static long Round(decimal value) => checked((long)decimal.Round(value, 0, MidpointRounding.AwayFromZero));
    public static long? Principal(long value, long? gain) => gain is { } g && value - g >= 0 ? value - g : null;
    public static string Format(long? value) => value is { } cents ? "¥ " + (cents / 100m).ToString("N2", CultureInfo.GetCultureInfo("zh-CN")) : "—";
    public static string Input(long? value) => value is { } cents ? (cents / 100m).ToString("0.##", CultureInfo.InvariantCulture) : "";
}
public static class Day
{
    public static string Today => DateOnly.FromDateTime(DateTime.Now).ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
    public static bool Valid(string? text) => DateOnly.TryParseExact(text, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out _);
    public static DateOnly Parse(string text) => DateOnly.ParseExact(text, "yyyy-MM-dd", CultureInfo.InvariantCulture);
    public static string AddMonths(string day, int months) => Parse(day).AddMonths(months).ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
    public static string MonthEnd(string month) => Parse(month + "-01").AddMonths(1).AddDays(-1).ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
    public static string PreviousMonth(string month) => AddMonths(month + "-01", -1)[..7];
    public static int Days(string from, string to) => Math.Max(0, Parse(to).DayNumber - Parse(from).DayNumber);
    public static string Min(string a, string b) => string.CompareOrdinal(a, b) <= 0 ? a : b;
    public static string Max(string a, string b) => string.CompareOrdinal(a, b) >= 0 ? a : b;
}
