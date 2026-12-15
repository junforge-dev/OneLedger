using Microsoft.Data.Sqlite;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace OneLedger.Core;

public sealed class LedgerBackup : Extensible
{
    [JsonRequired] public Ledger Ledger { get; set; } = new();
    [JsonRequired] public Dictionary<string, byte[]> Images { get; set; } = [];
    public byte[]? ClassificationSettings { get; set; }
    public static string Hash(byte[] bytes) => Convert.ToHexStringLower(SHA256.HashData(bytes));
    public void Validate()
    {
        Check.That(Ledger is not null && Images is not null, "备份缺少账本或原图");
        Ledger!.Validate();
        Check.That(Images!.Keys.ToHashSet().SetEquals(Ledger.Sources.Select(s => s.File)), "备份原图缺失或包含未关联图片");
        foreach (var s in Ledger.Sources) Check.That(Images[s.File] is { } bytes && Hash(bytes) == s.Id, "备份原图校验失败");
        if (ClassificationSettings is { } settings)
        {
            Check.That(settings.Length < 1_000_000, "分类设置过大");
            using var doc = JsonDocument.Parse(settings);
            Check.That(doc.RootElement.ValueKind == JsonValueKind.Object && doc.RootElement.TryGetProperty("online", out var online) && online.ValueKind is JsonValueKind.True or JsonValueKind.False && doc.RootElement.TryGetProperty("keywords", out var words) && words.ValueKind == JsonValueKind.Object && words.EnumerateObject().All(p => p.Value.ValueKind == JsonValueKind.String), "备份分类设置无效");
        }
    }
    public static LedgerBackup Read(string path)
    {
        Check.That(new FileInfo(path).Length <= 500_000_000, "备份文件超过 500 MB");
        using var stream = File.OpenRead(path);
        var backup = JsonSerializer.Deserialize<LedgerBackup>(stream, LedgerJson.Options) ?? throw new InvalidDataException("备份内容为空");
        backup.Validate(); return backup;
    }
    public void Write(string path)
    {
        Validate();
        AtomicFile.Write(path, JsonSerializer.SerializeToUtf8Bytes(this, LedgerJson.Options));
    }
}
public static class AtomicFile
{
    public static void Write(string path, byte[] bytes)
    {
        var temp = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
        try
        {
            using (var file = new FileStream(temp, FileMode.CreateNew, FileAccess.Write, FileShare.None)) { file.Write(bytes); file.Flush(true); }
            File.Move(temp, path, true);
        }
        finally { if (File.Exists(temp)) File.Delete(temp); }
    }
}
public sealed class LedgerStore : IDisposable
{
    private readonly SqliteConnection database;
    private readonly FileStream processLock;
    public string Folder { get; }
    public Ledger Ledger { get; private set; } = new();
    public byte[]? ClassificationSettings { get; private set; }
    public LedgerStore(string? folder = null)
    {
        Folder = folder ?? Environment.GetEnvironmentVariable("ONELEDGER_DATA_DIR") ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "OneLedger");
        Directory.CreateDirectory(Folder);
        Directory.CreateDirectory(Path.Combine(Folder, "Originals"));
        // One writer per directory, including two separately launched executables.
        processLock = new FileStream(Path.Combine(Folder, "ledger.lock"), FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.None);
        database = new SqliteConnection(new SqliteConnectionStringBuilder { DataSource = Path.Combine(Folder, "ledger.sqlite"), Pooling = false }.ToString());
        try
        {
            database.Open();
            using var setup = database.CreateCommand();
            setup.CommandText = "PRAGMA journal_mode=WAL; PRAGMA synchronous=FULL; CREATE TABLE IF NOT EXISTS ledger(id INTEGER PRIMARY KEY CHECK(id=1),json BLOB NOT NULL); CREATE TABLE IF NOT EXISTS settings(id INTEGER PRIMARY KEY CHECK(id=1),json BLOB);";
            setup.ExecuteNonQuery();
            using var read = database.CreateCommand(); read.CommandText = "SELECT json FROM ledger WHERE id=1";
            if (read.ExecuteScalar() is byte[] bytes)
            {
                Ledger = JsonSerializer.Deserialize<Ledger>(bytes, LedgerJson.Options) ?? throw new InvalidDataException("数据库内容为空");
                Ledger.Validate();
            }
            else Save(Ledger, null);
            read.CommandText = "SELECT json FROM settings WHERE id=1";
            ClassificationSettings = read.ExecuteScalar() as byte[];
        }
        catch { database.Dispose(); processLock.Dispose(); throw; }
    }
    private void Save(Ledger ledger, byte[]? classification)
    {
        ledger.Validate();
        using var transaction = database.BeginTransaction();
        using var write = database.CreateCommand(); write.Transaction = transaction;
        write.CommandText = "INSERT INTO ledger(id,json) VALUES(1,$json) ON CONFLICT(id) DO UPDATE SET json=excluded.json";
        write.Parameters.AddWithValue("$json", JsonSerializer.SerializeToUtf8Bytes(ledger, LedgerJson.Options)); write.ExecuteNonQuery();
        write.Parameters.Clear(); write.CommandText = "INSERT INTO settings(id,json) VALUES(1,$json) ON CONFLICT(id) DO UPDATE SET json=excluded.json";
        write.Parameters.AddWithValue("$json", (object?)classification ?? DBNull.Value); write.ExecuteNonQuery();
        transaction.Commit();
    }
    public void Update(Action<Ledger> change, IReadOnlyDictionary<string, byte[]>? images = null)
    {
        var next = LedgerJson.Clone(Ledger); change(next); next.Validate();
        var created = new List<string>();
        try
        {
            if (images is not null) WriteImages(next, images, created);
            foreach (var source in next.Sources) Check.That(File.Exists(SourcePath(source.Id, next)), "原图文件缺失，未保存账本");
            Save(next, ClassificationSettings); Ledger = next;
        }
        catch { foreach (var file in created) File.Delete(file); throw; }
    }
    private void WriteImages(Ledger ledger, IReadOnlyDictionary<string, byte[]> images, List<string> created)
    {
        foreach (var (name, data) in images)
        {
            var source = ledger.Sources.SingleOrDefault(s => s.File == name);
            Check.That(source is not null && LedgerBackup.Hash(data) == source.Id, "原图文件校验失败");
            var path = Path.Combine(Folder, "Originals", name);
            if (File.Exists(path)) Check.That(File.ReadAllBytes(path).SequenceEqual(data), "本机原图同名但内容不同，操作已停止");
            else { AtomicFile.Write(path, data); created.Add(path); }
        }
    }
    public string SourcePath(string hash, Ledger? ledger = null)
    {
        var source = (ledger ?? Ledger).Sources.Single(s => s.Id == hash);
        return Path.Combine(Folder, "Originals", source.File);
    }
    public LedgerBackup Capture()
    {
        var backup = new LedgerBackup { Ledger = LedgerJson.Clone(Ledger), ClassificationSettings = ClassificationSettings,
            Images = Ledger.Sources.ToDictionary(s => s.File, s => File.ReadAllBytes(SourcePath(s.Id))) };
        backup.Validate(); return backup;
    }
    public string Restore(LedgerBackup backup)
    {
        backup.Validate();
        var safety = Path.Combine(Folder, "BeforeRestore-" + DateTime.Now.ToString("yyyyMMdd-HHmmss") + "-" + Guid.NewGuid().ToString("N")[..8] + ".oneledger");
        Capture().Write(safety);
        var created = new List<string>();
        try
        {
            WriteImages(backup.Ledger, backup.Images, created);
            var next = LedgerJson.Clone(backup.Ledger);
            var settings = backup.ClassificationSettings ?? ClassificationSettings;
            Save(next, settings); Ledger = next; ClassificationSettings = settings;
        }
        catch { foreach (var file in created) File.Delete(file); throw; }
        return safety;
    }
    public void Dispose() { database.Dispose(); processLock.Dispose(); }
}
