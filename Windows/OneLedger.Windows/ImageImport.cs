using System.Windows.Media.Imaging;
using Windows.Globalization;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;
using Windows.Storage.Streams;
using OneLedger.Core;

namespace OneLedger.Windows;

internal sealed class ImportImage
{
    public ImportSource Source { get; set; } = new();
    public byte[] Bytes { get; set; } = [];
    public string DisplayName { get; set; } = "";
    public string Date { get; set; } = Day.Today;
    public string Account { get; set; } = "";
    public string Note { get; set; } = "";
    public bool Reviewed { get; set; }
    public List<ImportRow> Rows { get; set; } = [];
}
internal static class ImageImport
{
    public static ImportImage Read(string path)
    {
        Check.That(new FileInfo(path).Length <= 30_000_000, "单张图片不能超过 30 MB");
        var bytes = File.ReadAllBytes(path);
        _ = Bitmap(bytes); // Validate actual image encoding before accepting the original.
        var hash = LedgerBackup.Hash(bytes); var extension = Path.GetExtension(path).ToLowerInvariant();
        Check.That(new[] { ".png", ".jpg", ".jpeg", ".bmp" }.Contains(extension), "请选择 PNG、JPEG 或 BMP 图片");
        return new() { Bytes = bytes, DisplayName = Path.GetFileName(path), Source = new() { Id = hash, File = hash + extension } };
    }
    public static BitmapImage Bitmap(byte[] bytes)
    {
        using var stream = new MemoryStream(bytes);
        var image = new BitmapImage(); image.BeginInit(); image.CacheOption = BitmapCacheOption.OnLoad; image.StreamSource = stream; image.EndInit(); image.Freeze(); return image;
    }
    public static async Task Recognize(ImportImage image)
    {
        try { _ = global::Windows.ApplicationModel.Package.Current.Id; }
        catch (Exception error) { throw new InvalidDataException("Windows 系统 OCR 需要 MSIX 安装版。当前便携版可查看原图并手工添加条目。", error); }
        var chinese = OcrEngine.AvailableRecognizerLanguages.FirstOrDefault(l => l.LanguageTag.StartsWith("zh", StringComparison.OrdinalIgnoreCase));
        var engine = chinese is null ? OcrEngine.TryCreateFromUserProfileLanguages() : OcrEngine.TryCreateFromLanguage(chinese);
        if (engine is null) throw new InvalidDataException("Windows 尚未安装 OCR 语言。可在系统语言设置中安装简体中文的文字识别组件，或手工添加核对条目。");
        using var stream = new InMemoryRandomAccessStream();
        using (var writer = new DataWriter(stream.GetOutputStreamAt(0))) { writer.WriteBytes(image.Bytes); await writer.StoreAsync(); await writer.FlushAsync(); }
        stream.Seek(0);
        var decoder = await global::Windows.Graphics.Imaging.BitmapDecoder.CreateAsync(stream);
        var scale = Math.Min(1, OcrEngine.MaxImageDimension / (double)Math.Max(decoder.PixelWidth, decoder.PixelHeight));
        var transform = new BitmapTransform { ScaledWidth = (uint)Math.Max(1, decoder.PixelWidth * scale), ScaledHeight = (uint)Math.Max(1, decoder.PixelHeight * scale) };
        using var bitmap = await decoder.GetSoftwareBitmapAsync(BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied, transform, ExifOrientationMode.RespectExifOrientation, ColorManagementMode.DoNotColorManage);
        var result = await engine.RecognizeAsync(bitmap);
        image.Source.RawText = string.Join("\n", result.Lines.Select(l => l.Text));
        var boxes = new List<OcrBox>();
        foreach (var line in result.Lines)
        {
            string text = ""; double x = 0, y = 0, right = 0, bottom = 0;
            void Flush() { if (text.Length > 0) boxes.Add(new(text, x / bitmap.PixelWidth, y / bitmap.PixelHeight, (right - x) / bitmap.PixelWidth, (bottom - y) / bitmap.PixelHeight)); text = ""; }
            foreach (var word in line.Words)
            {
                var rect = word.BoundingRect;
                if (text.Length > 0 && rect.X - right > bitmap.PixelWidth * .025) Flush();
                if (text.Length == 0) { x = rect.X; y = rect.Y; right = rect.Right; bottom = rect.Bottom; }
                text += word.Text; right = Math.Max(right, rect.Right); bottom = Math.Max(bottom, rect.Bottom); y = Math.Min(y, rect.Y);
            }
            Flush();
        }
        image.Account = ScreenshotParser.Platform(boxes);
        image.Rows = ScreenshotParser.Parse(boxes);
    }
}
