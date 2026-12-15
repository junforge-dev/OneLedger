using System.Text.Json;
using System.Text.Json.Nodes;
using OneLedger.Core;

var tests = new List<(string Name, Action Run)>();
void Test(string name, Action run) => tests.Add((name, run));
void Equal<T>(T actual, T expected) { if (!EqualityComparer<T>.Default.Equals(actual, expected)) throw new Exception($"Expected {expected}, received {actual}"); }
void True(bool value) { if (!value) throw new Exception("Expected true"); }
void Throws(Action run) { try { run(); } catch (Exception) { return; } throw new Exception("Expected rejection"); }
Ledger Book() => new();
Asset Fund(Ledger l, string name = "测试基金") { var a = new Asset { Owner = l.People[0].Id, Account = "测试平台", Name = name, Kind = Kinds.Fund }; l.Assets.Add(a); return a; }
Loan Borrowed(string method = Kinds.Principal) => new() { Person = "测试借款", Direction = Kinds.Borrowed, Principal = 100001, AnnualRate = 12, Months = 12, Method = method, Start = "2026-01-01", FirstDue = "2026-02-01" };
var root = Path.Combine(Path.GetTempPath(), "oneledger-tests-" + Guid.NewGuid()); Directory.CreateDirectory(root);
var fixture = Path.Combine(AppContext.BaseDirectory, "Fixtures", "mac.oneledger");
var expectedPath = Path.Combine(AppContext.BaseDirectory, "Fixtures", "mac-expected.json");

Test("Money parses cents without floating-point drift", () => { Equal(Money.Parse("￥1,234.56"), 123456L); Equal(Money.Parse("−0.01"), -1L); Equal(Money.Parse("1000000000000"), Money.Limit); Equal(Money.Round(1.5m), 2L); Equal(Money.Round(-1.5m), -2L); });
Test("Money rejects malformed and overflowing input", () => { foreach (var text in new[] { "1.001", "1元", "1e3", "NaN", "", "1000000000001", "1.2.3" }) Throws(() => Money.Parse(text)); });
Test("Unknown cost remains unknown", () => { Equal(Money.Principal(100, null), null); Equal(Money.Principal(100, 110), null); Equal(Money.Principal(100, -10), 110L); });
Test("Calendar handles leap day and month boundaries", () => { Equal(Day.AddMonths("2024-01-31", 1), "2024-02-29"); Equal(Day.MonthEnd("2024-02"), "2024-02-29"); True(!Day.Valid("2026-02-29")); True(!Day.Valid("2026-2-01")); });
Test("Carried totals never create monthly valuations", () =>
{
    var ledger = Book(); var fund = Fund(ledger);
    ledger.Put(new() { Asset = fund.Id, Date = "2024-02-29", Value = 10000 });
    Equal(ledger.Totals(null, "2024-04-30").Assets, 10000L);
    Equal(ledger.Review(null, "2024-04-30").Lines.Single().Current!.Date, "2024-02-29");
    True(ledger.InMonth(fund.Id, "2024-04") is null);
    Equal(ledger.Month("2024-04", null).Value, 0L);
    Equal(ledger.Valuations.Count, 1);
});
Test("Review separates partial updates, zero and household members", () =>
{
    var l = Book(); l.People.Add(new() { Name = "另一本" });
    var a = Fund(l, "甲"); var b = Fund(l, "乙"); var c = Fund(l, "丙"); c.Owner = l.People[1].Id;
    l.Put(new() { Asset = a.Id, Date = "2024-02-29", Value = 10 });
    l.Put(new() { Asset = b.Id, Date = "2024-02-29", Value = 20 });
    l.Put(new() { Asset = c.Id, Date = "2024-02-29", Value = 25 });
    l.Put(new() { Asset = a.Id, Date = "2024-03-02", Value = 14 });
    l.Put(new() { Asset = b.Id, Date = "2024-03-21", Value = 0 });
    var all = l.Review(null, "2024-03-20");
    Equal(all.PreviousDate, "2024-02-29"); Equal(all.PendingCount, 2); Equal(all.NetChange, -16L);
    Equal(all.Current.Net, 39L); Equal(all.Lines[0].Status, BalanceStatus.Missing);
    Equal(all.Lines.Single(row => row.Asset.Id == c.Id).Status, BalanceStatus.Carried);
    var mine = l.Review(a.Owner, "2024-03-21");
    Equal(mine.PendingCount, 0); Equal(mine.Lines.Count, 2); Equal(mine.Current.Net, 14L);
    Equal(mine.Lines.Single(row => row.Asset.Id == b.Id).Status, BalanceStatus.Cleared);
});
Test("Debt is never carried and contributes the opposite sign", () =>
{
    var l = Book(); var cash = Fund(l); cash.Kind = Kinds.Cash;
    var debt = Fund(l, "信用卡"); debt.Kind = Kinds.Debt;
    l.Put(new() { Asset = cash.Id, Date = "2024-02-29", Value = 10000 });
    l.Put(new() { Asset = debt.Id, Date = "2024-02-29", Value = 7000 });
    l.Put(new() { Asset = cash.Id, Date = "2024-03-02", Value = 12000 });
    var review = l.Review(null, "2024-03-15");
    Equal(review.Current.Debt, 0L); Equal(review.Changes.Last().Impact, 7000L);
    Equal(review.NetChange, 9000L); Equal(review.Changes.Sum(c => c.Impact), 9000L);
});
Test("Flows with no valuation are visible but no baseline produces no change", () =>
{
    var l = Book(); var a = Fund(l);
    l.Flows.Add(new() { Asset = a.Id, Date = "2024-01-15", Kind = "申购", Amount = 123 });
    Equal(l.Review(null, "2024-01-14").Lines.Count, 0);
    var pending = l.Review(null, "2024-01-16");
    Equal(pending.NetChange, null); Equal(pending.Lines.Single().Status, BalanceStatus.Activity);
});
Test("Cash suggestions never transfer old notes or silently create balances", () =>
{
    var l = Book(); var a = Fund(l, "存款"); a.Kind = Kinds.Cash;
    l.Put(new() { Asset = a.Id, Date = "2024-01-31", Value = 1519, Note = "旧备注" });
    var rows = l.CashSuggestions(a.Owner, "2024-02-29", []);
    var entry = rows.Single(); Equal(entry.Amount, ""); Equal(entry.Note, ""); Equal(entry.PreviousAmount, 1519L);
    Equal(l.CashSuggestions(a.Owner, "2024-02-29", rows).Length, 0);
    Equal(l.CashSuggestions(a.Owner, "2024-02-29", [new() { Account = a.Account, Name = a.Name }]).Length, 0);
    Throws(() => l.ApplyCashBalances(rows, a.Owner, "2024-02-29")); Equal(l.Valuations.Count, 1);
    entry.Amount = "11.25"; l.ApplyCashBalances(rows, a.Owner, "2024-02-29");
    Equal(l.Assets.Count, 1); Equal(l.Review(a.Owner, "2024-02-29").NetChange, -394L);
});
Test("Archive round-trip freezes history, excludes principal, and can be reversed", () =>
{
    var l = Book(); var loan = Borrowed(); loan.Owner = l.People[0].Id; l.Loans.Add(loan);
    var reference = new LoanSnapshot(loan, "2026-02-10");
    loan.ArchivedOn = "2026-02-10"; l.Validate();
    var restored = LedgerJson.Clone(l);
    var archived = restored.Loans.Single();
    True(archived.IsArchived); Equal(restored.Totals(null, "2026-01-11").Debt, 0L);
    var frozen = new LoanSnapshot(archived, "2027-11-01");
    Equal(frozen.Balance, reference.Balance); Equal(frozen.PaidTotal, reference.PaidTotal);
    archived.ArchivedOn = null; Equal(restored.Totals(null, "2026-01-11").Debt, loan.Principal);
    archived.ArchivedOn = "not-a-date"; Throws(() => restored.Validate());
});
Test("Staged loan preserves cents and separates principal recognition from interest", () =>
{
    var loan = Borrowed(); loan.Direction = Kinds.Lent; loan.Principal = 120000; loan.Months = 5;
    loan.IntroductoryInterest = new() { Months = 2, AnnualRate = 6 }; loan.Validate();
    var rows = LedgerJson.Clone(loan).Schedule();
    Equal(rows[0].Principal, 0L); Equal(rows[0].Interest, 600L);
    Equal(rows[1].Principal, 0L); Equal(rows[2].Principal, 40000L);
    Equal(rows[2].Interest, 1200L); Equal(rows.Sum(r => r.Principal), loan.Principal);
    Equal(new LoanSnapshot(loan, "2025-12-10").Balance, (120000L, 0L));
    loan.Method = Kinds.Annuity; Equal(loan.Schedule().Sum(r => r.Principal), 120000L);
    loan.IntroductoryInterest.Months = 5; Throws(() => loan.Validate());
});
Test("Deleting a month preserves older valuations and flows", () => { var l = Book(); var a = Fund(l); l.Put(new() { Asset = a.Id, Date = "2026-07-31", Value = 100 }); l.Put(new() { Asset = a.Id, Date = "2026-08-31", Value = 200 }); l.Flows.Add(new() { Asset = a.Id, Date = "2026-08-02", Amount = 100 }); l.DeleteMonth(a.Id, "2026-08"); Equal(l.Valuations.Count, 1); Equal(l.Flows.Count, 1); });
Test("Monthly profit requires snapshots and explicit confirmation", () =>
{
    var l = Book(); var a = Fund(l); l.Put(new() { Asset = a.Id, Date = "2026-07-31", Value = 10000 }); l.Put(new() { Asset = a.Id, Date = "2026-08-31", Value = 14000 });
    l.Flows.Add(new() { Asset = a.Id, Date = "2026-08-02", Amount = 3000 }); Equal(l.Month("2026-08", null).Profit, null);
    l.Confirmations.Add(new() { Asset = a.Id, Month = "2026-08" }); Equal(l.Month("2026-08", null).Profit, 1000L);
    l.Valuations[1].Pending = 10; Equal(l.Month("2026-08", null).Profit, null);
});
Test("Missing asset with flows prevents complete profit", () => { var l = Book(); var a = Fund(l); l.Flows.Add(new() { Asset = a.Id, Date = "2026-08-01", Amount = 100 }); Equal(l.Month("2026-08", null).Missing, 1); Equal(l.Month("2026-08", null).Profit, null); });
Test("All repayment schedules conserve cents", () => { foreach (var method in Kinds.Methods) { var loan = Borrowed(method); loan.Validate(); Equal(loan.Schedule().Sum(r => r.Principal), loan.Principal); } });
Test("High rate long annuity stays finite", () => { var l = Borrowed(Kinds.Annuity); l.AnnualRate = 100; l.Months = 360; l.Principal = Money.Limit; l.Validate(); Equal(l.Schedule().Sum(r => r.Principal), l.Principal); });
Test("Zero interest annuity distributes final rounding", () => { var l = Borrowed(Kinds.Annuity); l.AnnualRate = 0; Equal(l.Schedule().Sum(r => r.Interest), 0); Equal(l.Schedule().Sum(r => r.Principal), 100001); });
Test("Credit card fees and principal preserve remainders", () => { var l = Borrowed(); l.CreditCard = new() { TotalFee = 1001 }; Equal(l.Schedule().Sum(r => r.Interest), 1001); Equal(l.Schedule().Sum(r => r.Principal), 100001); l.CreditCard.FeeUpfront = true; Equal(l.Schedule()[0].Interest, 1001); Equal(l.Schedule()[1].Interest, 0); });
Test("Actual payments reduce principal only from payment date", () => { var l = Borrowed(); l.Payments.Add(new() { Installment = 1, Date = "2026-02-01", Principal = 500 }); l.Validate(); Equal(l.Remaining("2026-01-31"), 100001); Equal(l.Remaining("2026-02-01"), 99501); });
Test("Overpayment is rejected", () => { var l = Borrowed(); l.Payments.Add(new() { Installment = 1, Date = "2026-02-01", Principal = 100000 }); Throws(l.Validate); });
Test("Lent automatic receipt and explicit unpaid match Mac rules", () => { var l = Borrowed(); l.Direction = Kinds.Lent; var first = l.Schedule()[0]; Equal(l.Remaining("2026-02-01"), l.Principal); Equal(l.Remaining("2026-02-02"), l.Principal - first.Principal); l.Receipts = [new() { Installment = 1, Received = false, DeferredDate = "2026-04-01" }]; Equal(l.Remaining("2026-02-02"), l.Principal); Equal(l.DueDate(first), "2026-04-01"); l.Validate(); });
Test("Partial receipt is never automatically topped up", () => { var l = Borrowed(); l.Direction = Kinds.Lent; l.Payments.Add(new() { Installment = 1, Date = "2026-02-01", Principal = 100 }); Equal(l.Remaining("2026-02-02"), l.Principal - 100); });
Test("On-demand daily interest stops on returned principal", () => { var l = Borrowed(Kinds.LumpSum); l.OnDemand = true; l.Principal = 365000; l.AnnualRate = 10; l.Payments.Add(new() { Installment = 1, Date = "2026-01-11", Principal = 365000 }); Equal(l.Schedule("2026-02-01")[0].Interest, 1000); Equal(l.Remaining("2026-02-01"), 0); l.Validate(); });
Test("On-demand monthly principal uses installment zero", () => { var l = Borrowed(Kinds.InterestOnly); l.OnDemand = true; l.Payments.Add(new() { Installment = 0, Date = "2026-01-16", Principal = 50000 }); l.Validate(); True(l.Schedule("2026-02-01").Any(r => r.Number == 0)); True(l.Schedule("2026-02-01")[0].Interest < Money.Round(l.Principal * l.AnnualRate / 1200)); });
Test("Invalid methods, rates and periods are rejected", () => { var l = Borrowed(); l.Months = 361; Throws(l.Validate); l.Months = 12; l.AnnualRate = .1234567m; Throws(l.Validate); l.AnnualRate = 1; l.OnDemand = true; Throws(l.Validate); });
Test("Pension total counts once with unknown gain", () => { var l = Book(); var a = Fund(l); a.Kind = Kinds.Pension; l.PutPension(new() { Asset = a.Id, Date = "2026-08-31", Total = 10000, Cash = 1000, Holdings = [new() { Name = "产品", Value = 9000 }] }); l.Validate(); Equal(l.Totals(null, "2026-08-31").Pension, 10000); Equal(l.Month("2026-08", null, Kinds.Pension).Cost, null); });
Test("Pension detail and annual deposit limits enforced", () => { var l = Book(); var a = Fund(l); a.Kind = Kinds.Pension; l.PutPension(new() { Asset = a.Id, Date = "2026-08-31", Total = 100, Cash = 101 }); Throws(l.Validate); l.PensionSnapshots!.Clear(); l.PensionMovements = [new() { Asset = a.Id, Date = "2026-08-31", Amount = 1200001 }]; Throws(l.Validate); });
Test("Screenshot independent sources sum; reimport is idempotent", () =>
{
    var l = Book(); var a = new Asset { Owner = l.People[0].Id, Account = "平台", Name = "测试基金" };
    var first = new ScreenshotHolding { Source = new string('a', 64), Date = "2026-08-31", Value = 10000, Gain = 1000 };
    True(l.ApplyScreenshot(a, first)); True(!l.ApplyScreenshot(LedgerJson.Clone(a), first));
    True(l.ApplyScreenshot(LedgerJson.Clone(a), new() { Source = new string('b', 64), Date = "2026-08-30", Value = 20000, Gain = 2000 }));
    Equal(l.InMonth(a.Id, "2026-08")!.Value, 30000); Equal(l.InMonth(a.Id, "2026-08")!.Cost, 27000L);
    first = LedgerJson.Clone(first); first.Value = 11000; l.ApplyScreenshot(LedgerJson.Clone(a), first); Equal(l.InMonth(a.Id, "2026-08")!.Value, 31000);
});
Test("Removing one screenshot preserves other sources and months", () =>
{
    var l = Book(); var a = new Asset { Owner = l.People[0].Id, Account = "平台", Name = "测试基金" };
    l.ApplyScreenshot(a, new() { Source = "a", Date = "2026-08-31", Value = 100 }); l.ApplyScreenshot(LedgerJson.Clone(a), new() { Source = "b", Date = "2026-08-31", Value = 200 });
    l.Put(new() { Asset = a.Id, Date = "2026-07-31", Value = 50 }); l.RemoveScreenshot(new() { Owner = a.Owner, Month = "2026-08", Source = "a" });
    Equal(l.InMonth(a.Id, "2026-08")!.Value, 200); Equal(l.InMonth(a.Id, "2026-07")!.Value, 50);
});
Test("Ambiguous fund names do not silently merge", () => { var l = Book(); var a = Fund(l); a.Code = "000001"; var b = Fund(l); b.Code = "000002"; Throws(() => l.MatchingAsset(new() { Owner = a.Owner, Account = a.Account, Name = a.Name })); });
Test("Empty OCR layout requires manual input", () => Equal(ScreenshotParser.Parse([new("账户总览", .1, .1, .2, .02), new("99999", .5, .15, .2, .02)]).Count, 0));
Test("OCR amount parser handles separator errors", () => { Equal(ScreenshotParser.Number("1.234.56元"), 123456L); Equal(ScreenshotParser.Number("12.3%"), null); });
Test("OCR fund row extracts aligned amount and gain", () =>
{
    var rows = ScreenshotParser.Parse([new("测试科技基金", .08, .4, .30, .02), new("1,000.00", .52, .4, .12, .02), new("+50.00", .78, .4, .14, .02)]);
    Equal(rows.Count, 1); Equal(rows[0].Name, "测试科技基金"); Equal(rows[0].Value, "1000"); Equal(rows[0].Gain, "50"); Equal(rows[0].Category, "科技");
});
Test("Missing required backup fields are rejected", () => Throws(() => JsonSerializer.Deserialize<Ledger>("{\"version\":1}", LedgerJson.Options)));
Test("Unknown extension fields survive round trip", () => { var node = JsonNode.Parse(File.ReadAllText(fixture))!; node["ledger"]!["futureSetting"] = "preserve"; var b = JsonSerializer.Deserialize<LedgerBackup>(node.ToJsonString(), LedgerJson.Options)!; b.Validate(); Equal(JsonNode.Parse(JsonSerializer.Serialize(b, LedgerJson.Options))!["ledger"]!["futureSetting"]!.GetValue<string>(), "preserve"); });
Test("Swift backup decodes all nested models and attachments", () => { var b = LedgerBackup.Read(fixture); True(b.Ledger.PensionSnapshots!.Count > 0); True(b.Ledger.Loans.Any(l => l.Receipts?.Any(r => r.ReminderAt is not null) == true)); True(b.ClassificationSettings is not null); });
Test("Corrupt original and path traversal are rejected", () => { var b = LedgerBackup.Read(fixture); b.Images[b.Images.Keys.First()] = [1, 2, 3]; Throws(b.Validate); b = LedgerBackup.Read(fixture); b.Ledger.Sources[0].File = "../ledger.sqlite"; Throws(b.Validate); });
Test("Duplicate identities, invalid enums and excessive amounts reject", () => { var b = LedgerBackup.Read(fixture); b.Ledger.Valuations[0].Gain = long.MinValue; Throws(b.Validate); b = LedgerBackup.Read(fixture); b.Ledger.Assets[0].Kind = "invalid"; Throws(b.Validate); b = LedgerBackup.Read(fixture); b.Ledger.Assets.Add(LedgerJson.Clone(b.Ledger.Assets[0])); Throws(b.Validate); });
Test("SQLite persists initial book identity across launches", () => { var folder = Path.Combine(root, "persist"); Guid id; using (var s = new LedgerStore(folder)) id = s.Ledger.People[0].Id; using var reopened = new LedgerStore(folder); Equal(reopened.Ledger.People[0].Id, id); });
Test("Invalid save leaves both memory and database untouched", () => { var folder = Path.Combine(root, "invalid-save"); using (var s = new LedgerStore(folder)) { var name = s.Ledger.People[0].Name; Throws(() => s.Update(l => l.People.Clear())); Equal(s.Ledger.People[0].Name, name); } using var reopened = new LedgerStore(folder); Equal(reopened.Ledger.People.Count, 1); });
Test("Backup restore is atomic and creates a valid safety copy", () =>
{
    using var s = new LedgerStore(Path.Combine(root, "restore")); s.Update(l => l.People[0].Name = "原账本"); var before = s.Ledger.People[0].Id;
    var damaged = LedgerBackup.Read(fixture); damaged.Images.Clear(); Throws(() => s.Restore(damaged)); Equal(s.Ledger.People[0].Id, before);
    var backup = LedgerBackup.Read(fixture); var safety = s.Restore(backup); Equal(LedgerBackup.Read(safety).Ledger.People[0].Name, "原账本");
    Equal(s.Capture().Ledger.Assets.Count, backup.Ledger.Assets.Count); True(s.Capture().Images.First().Value.SequenceEqual(backup.Images.First().Value));
    var output = args.Length > 0 ? args[0] : Path.Combine(root, "windows-roundtrip.oneledger"); s.Capture().Write(output); Console.WriteLine("Roundtrip backup: " + output);
});
Test("Conflicting immutable original never overwrites current data", () => { using var s = new LedgerStore(Path.Combine(root, "conflict")); var backup = LedgerBackup.Read(fixture); File.WriteAllBytes(Path.Combine(s.Folder, "Originals", backup.Ledger.Sources[0].File), [1]); var id = s.Ledger.People[0].Id; Throws(() => s.Restore(backup)); Equal(s.Ledger.People[0].Id, id); Equal(File.ReadAllBytes(Path.Combine(s.Folder, "Originals", backup.Ledger.Sources[0].File))[0], (byte)1); });
Test("Swift loan schedule and remaining principal parity", () =>
{
    var ledger = LedgerBackup.Read(fixture).Ledger; using var expected = JsonDocument.Parse(File.ReadAllBytes(expectedPath));
    foreach (var item in expected.RootElement.GetProperty("loans").EnumerateArray())
    {
        var loan = ledger.Loans.Single(l => l.Id == item.GetProperty("id").GetGuid()); var on = item.GetProperty("on").GetString()!;
        var rows = loan.Schedule(on); var reference = item.GetProperty("schedule").EnumerateArray().ToArray(); Equal(rows.Count, reference.Length);
        for (var i = 0; i < rows.Count; i++) { Equal(rows[i].Number, reference[i].GetProperty("number").GetInt32()); Equal(rows[i].Date, reference[i].GetProperty("date").GetString()); Equal(rows[i].Principal, reference[i].GetProperty("principal").GetInt64()); Equal(rows[i].Interest, reference[i].GetProperty("interest").GetInt64()); }
        Equal(loan.Remaining(on), item.GetProperty("remaining").GetInt64());
        var snapshot = new LoanSnapshot(loan, on);
        Equal(snapshot.Balance.Principal, item.GetProperty("balancePrincipal").GetInt64());
        Equal(snapshot.Balance.Interest, item.GetProperty("balanceInterest").GetInt64());
        Equal(snapshot.PaidPrincipal, item.GetProperty("paidPrincipal").GetInt64());
        Equal(snapshot.PaidInterest, item.GetProperty("paidInterest").GetInt64());
        Equal(snapshot.UnpaidDueInterest, item.GetProperty("unpaidDueInterest").GetInt64());
        var pending = item.GetProperty("pending").EnumerateArray().ToArray(); Equal(snapshot.Pending.Count, pending.Length);
        for (var i = 0; i < pending.Length; i++) {
            Equal(snapshot.Pending[i].Installment.Number, pending[i].GetProperty("number").GetInt32());
            Equal(snapshot.Pending[i].Date, pending[i].GetProperty("date").GetString());
            Equal(snapshot.Pending[i].Principal, pending[i].GetProperty("principal").GetInt64());
            Equal(snapshot.Pending[i].Interest, pending[i].GetProperty("interest").GetInt64());
            Equal(snapshot.Pending[i].Unscheduled, pending[i].GetProperty("unscheduled").GetBoolean());
        }
    }
});
Test("Swift family and member totals parity", () =>
{
    var ledger = LedgerBackup.Read(fixture).Ledger; using var expected = JsonDocument.Parse(File.ReadAllBytes(expectedPath));
    foreach (var item in expected.RootElement.GetProperty("totals").EnumerateArray())
    {
        var totals = ledger.Totals(item.TryGetProperty("owner", out var owner) ? owner.GetGuid() : null, item.GetProperty("on").GetString()!);
        Equal(totals.Assets, item.GetProperty("assets").GetInt64()); Equal(totals.Debt, item.GetProperty("debt").GetInt64()); Equal(totals.Net, item.GetProperty("net").GetInt64());
    }
});
Test("Swift investment monthly report parity", () =>
{
    var ledger = LedgerBackup.Read(fixture).Ledger; using var expected = JsonDocument.Parse(File.ReadAllBytes(expectedPath));
    foreach (var item in expected.RootElement.GetProperty("months").EnumerateArray())
    {
        var report = ledger.Month(item.GetProperty("month").GetString()!, item.GetProperty("owner").GetGuid());
        long? Optional(string name) => item.TryGetProperty(name, out var value) ? value.GetInt64() : null;
        Equal(report.Value, item.GetProperty("value").GetInt64()); Equal(report.Cost, Optional("cost")); Equal(report.HoldingGain, Optional("holdingGain")); Equal(report.Profit, Optional("profit")); Equal(report.Missing, item.GetProperty("missing").GetInt32()); Equal(report.NetIn, item.GetProperty("netIn").GetInt64());
    }
});
Test("Borrowed dated payments default settled without mutating actual history", () => {
    var l = Borrowed(); var first = l.Schedule()[0];
    Equal(l.Remaining("2026-02-01"), l.Principal); Equal(l.Remaining("2026-02-02"), l.Principal - first.Principal);
    Equal(new LoanSnapshot(l, "2026-02-02").PaidTotal, first.Total); Equal(l.Payments.Count, 0);
    l.Payments.Add(new() { Installment = 1, Date = "2026-03-01", Principal = 100 });
    Equal(l.Remaining("2026-02-02"), l.Principal); Equal(new LoanSnapshot(l, "2026-02-02").PaidTotal, 0);
});
Test("Monthly callable interest defaults paid but principal stays outstanding", () => {
    var l = Borrowed(Kinds.InterestOnly); l.OnDemand = true;
    var snapshot = new LoanSnapshot(l, "2026-02-15"); Equal(snapshot.PaidPrincipal, 0); True(snapshot.PaidInterest > 0);
    Equal(snapshot.Balance.Principal, l.Principal); True(snapshot.Pending.Any(p => p.Unscheduled && p.Installment.Number == 0));
    l.Method = Kinds.LumpSum; Equal(new LoanSnapshot(l, "2026-02-15").PaidTotal, 0);
});
Test("Personal borrowing agreed interest and constraints", () => {
    var l = Borrowed(Kinds.LumpSum); l.Principal = 1000000; l.AnnualRate = 0; l.PersonalBorrowing = true; l.AgreedInterest = 50000; l.FirstDue = "2026-12-31";
    l.Payments.Add(new() { Installment = 1, Date = "2026-03-01", Principal = 200000, Interest = 10000 }); l.Validate();
    var s = new LoanSnapshot(l, "2026-11-01"); Equal(s.Balance, (800000L, 40000L)); Equal(s.PaidTotal, 210000); Equal(s.UnpaidDueInterest, 0);
    Equal(LedgerJson.Clone(l).AgreedInterest, 50000L); l.PersonalBorrowing = false; Throws(l.Validate);
    l.PersonalBorrowing = true; l.AnnualRate = 1; Throws(l.Validate);
});
Test("Accrued lending counts per-period earned interest and preserves deferred debt", () => {
    var l = Borrowed(Kinds.InterestOnly); l.Direction = Kinds.Lent; l.Principal = 120000; l.Months = 3;
    Equal(new LoanSnapshot(l, "2026-01-16").Balance.Interest, 581);
    Equal(new LoanSnapshot(l, "2026-02-15").Balance.Interest, 600);
    l.Receipts = [new() { Installment = 1, Received = false, DeferredDate = "2026-09-30" }];
    Equal(new LoanSnapshot(l, "2026-02-15").Balance.Interest, 1800);
    l.Payments.Add(new() { Installment = 2, Date = "2026-02-01", Interest = 1200 });
    Equal(new LoanSnapshot(l, "2026-02-15").Balance.Interest, 1200);
});
Test("Fixed monthly interest ignores partial principal and prorates final period", () => {
    var l = Borrowed(Kinds.InterestOnly); l.Direction = Kinds.Lent; l.OnDemand = true; l.Principal = 1000000; l.AnnualRate = 0; l.FixedMonthlyInterest = 30000;
    l.Payments = [new() { Installment = 0, Date = "2026-02-08", Principal = 200000 }, new() { Installment = 2, Date = "2026-02-10", Interest = 3000 }]; l.Validate();
    Equal(l.Schedule("2026-02-15").Single(r => r.Number == 2).Interest, 30000);
    Equal(new LoanSnapshot(l, "2026-02-15").Balance, (800000L, 12000L));
    l.Payments.Add(new() { Installment = 0, Date = "2026-02-15", Principal = 800000 }); l.Validate();
    Equal(l.Schedule("2026-02-15").Single(r => r.Number == 2).Interest, 15000);
    Equal(new LoanSnapshot(l, "2026-02-15").Balance, (0L, 12000L)); l.Direction = Kinds.Borrowed; Throws(l.Validate);
});
Test("Credit card account validates billing days and only adds monthly debt once", () => {
    var l = Book(); var a = Fund(l); a.Kind = Kinds.Debt; a.CreditCardAccount = new() { StatementDay = 1, RepaymentDay = 31 };
    l.Put(new() { Asset = a.Id, Date = "2026-08-31", Value = 10000 }); l.Validate(); Equal(l.Totals(null, "2026-08-31").Debt, 10000);
    Equal(LedgerJson.Clone(l).Assets[0].CreditCardAccount!.RepaymentDay, 31); a.CreditCardAccount.StatementDay = 0; Throws(l.Validate);
    a.CreditCardAccount.StatementDay = null; a.Kind = Kinds.Cash; Throws(l.Validate);
});
Test("Fund threshold aggregates across platforms before filtering and keeps unknown groups", () => {
    var l = Book(); var a = Fund(l); a.Code = "000001"; var b = Fund(l); b.Code = a.Code; b.Account = "另一个平台";
    var tiny = Fund(l, "小额基金"); var unknown = Fund(l, "未登记");
    l.Put(new() { Asset = a.Id, Date = "2026-08-01", Value = 100000, Gain = 0 }); l.Put(new() { Asset = b.Id, Date = "2026-08-01", Value = 110000 });
    l.Put(new() { Asset = tiny.Id, Date = "2026-08-01", Value = 199999 });
    var index = new MonthlyValuationIndex(l.Valuations, "2026-08", "2026-08-31"); var visible = index.VisibleFundIds(l.Assets, a.Owner, 200000);
    True(visible.Contains(a.Id) && visible.Contains(b.Id) && visible.Contains(unknown.Id) && !visible.Contains(tiny.Id));
    var group = index.Summaries(l.Assets, HoldingGrouping.Fund).Single(g => g.Key == a.Code); Equal(group.Value, 210000); Equal(group.Cost, null); Equal(group.Gain, null);
    Equal(l.Totals(a.Owner, "2026-08-31").Funds, 409999);
    Equal(new MonthlyValuationIndex(l.Valuations, "2026-09", "2026-09-30").Summaries(l.Assets, HoldingGrouping.Fund).Count, 0);
});
Test("Holdings sort numerically and keep unknown values last in either direction", () => {
    HoldingSummary[] rows = [new("a", "a", [], 20, 20, -20), new("b", "b", [], 100, 100, 5), new("c", "c", [], 1, null, null)];
    Equal(string.Join("", MonthlyValuationIndex.Sort(rows, HoldingSort.Cost, false).Select(r => r.Key)), "abc");
    Equal(string.Join("", MonthlyValuationIndex.Sort(rows, HoldingSort.Cost, true).Select(r => r.Key)), "bac");
    Equal(string.Join("", MonthlyValuationIndex.Sort(rows, HoldingSort.Gain, false).Select(r => r.Key)), "abc");
});
Test("Cash batch defaults name and atomically rejects invalid or duplicate rows", () => {
    var l = Book(); var owner = l.People[0].Id;
    Equal(l.ApplyCashBalances([new() { Account = "银行", Amount = "100.50", Note = "用途" }], owner, "2026-08-31"), 1);
    var a = l.Assets.Single(); Equal(a.Name, "余额"); Equal(l.InMonth(a.Id, "2026-08")!.Value, 10050); Equal(l.InMonth(a.Id, "2026-08")!.UserNote, "用途");
    Throws(() => l.ApplyCashBalances([new() { Account = "新银行", Amount = "200" }, new() { Account = "错误", Amount = "x" }], owner, "2026-08-31")); Equal(l.Assets.Count, 1);
    Throws(() => l.ApplyCashBalances([new() { Account = "银行", Amount = "200" }, new() { AssetId = a.Id, Account = "银行", Amount = "300" }], owner, "2026-08-31")); Equal(l.InMonth(a.Id, "2026-08")!.Value, 10050);
    l.ApplyCashBalances([new() { AssetId = a.Id, Account = "银行", Amount = "250" }], owner, "2026-09-30");
    Equal(l.InMonth(a.Id, "2026-08")!.Value, 10050); Equal(l.InMonth(a.Id, "2026-09")!.Value, 25000); Equal(l.InMonth(a.Id, "2026-10"), null);
});
Test("Cash batch cannot edit another book and failed store update persists nothing", () => {
    using var store = new LedgerStore(Path.Combine(root, "cash")); var owner = store.Ledger.People[0].Id;
    Throws(() => store.Update(l => l.ApplyCashBalances([new() { Account = "银行", Amount = "5" }, new() { Account = "", Amount = "6" }], owner, "2026-08-31"))); Equal(store.Ledger.Assets.Count, 0);
    store.Update(l => l.ApplyCashBalances([new() { Account = "银行", Amount = "5" }], owner, "2026-08-31"));
    var id = store.Ledger.Assets[0].Id; store.Update(l => l.People.Add(new() { Name = "其他人" }));
    Throws(() => store.Update(l => l.ApplyCashBalances([new() { AssetId = id, Account = "银行", Amount = "6" }], l.People[1].Id, "2026-08-31"))); Equal(store.Ledger.InMonth(id, "2026-08")!.Value, 500);
});
Test("User notes survive screenshot merge and removal while legacy system notes hide", () => {
    var l = Book(); var a = new Asset { Owner = l.People[0].Id, Account = "平台", Name = "基金" };
    l.ApplyScreenshot(a, new() { Source = "a", Date = "2026-08-31", Value = 100 }); l.InMonth(a.Id, "2026-08")!.Note = "长期持有";
    l.ApplyScreenshot(LedgerJson.Clone(a), new() { Source = "b", Date = "2026-08-31", Value = 200 }); Equal(l.InMonth(a.Id, "2026-08")!.UserNote, "长期持有");
    l.RemoveScreenshot(new() { Owner = a.Owner, Month = "2026-08", Source = "a" }); Equal(l.InMonth(a.Id, "2026-08")!.UserNote, "长期持有");
    foreach (var note in new[] { "截图核对入账", "存在买入中交易，金额口径需核对", "养老金账户总额（含产品明细）" }) Equal(new Valuation { Note = note }.UserNote, "");
});
var failed = 0;
try
{
    foreach (var (name, run) in tests) { try { run(); Console.WriteLine("PASS " + name); } catch (Exception e) { failed++; Console.Error.WriteLine("FAIL " + name + "\n" + e); } }
    Console.WriteLine($"{tests.Count - failed}/{tests.Count} tests passed");
}
finally { Directory.Delete(root, true); }
return failed == 0 ? 0 : 1;
