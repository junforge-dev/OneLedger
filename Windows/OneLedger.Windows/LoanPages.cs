using System.Globalization;
using System.Windows;
using System.Windows.Controls;
using Microsoft.Win32;
using OneLedger.Core;

namespace OneLedger.Windows;

internal sealed record LoanItem(Loan Loan, string On)
{
    public string Person => Loan.Person;
    public string Principal => Money.Format(Loan.Principal);
    public LoanSnapshot Snapshot { get; } = new(Loan, On);
    public string Remaining => Money.Format(Snapshot.Balance.Principal);
    public string Paid => Money.Format(Snapshot.PaidTotal);
    public string Kind => Loan.IsPersonalBorrowing ? "个人借入" : Loan.CreditCard is not null ? "信用卡分期" : Loan.Direction == Kinds.Lent ? "借出" : "机构贷款";
    public string Method => Loan.IntroductoryInterest is { } phase ? $"前{phase.Months}期只收息 · {Loan.Method}" : Loan.CreditCard is not null ? "信用卡分期" : Loan.IsOnDemand ? Loan.Method + " · 随借随还" : Loan.Method;
    public string Rate => Loan.IntroductoryInterest is { } phase ? $"{phase.AnnualRate:0.######}% → {Loan.AnnualRate:0.######}%" : Loan.FixedMonthlyInterest is { } monthly ? Money.Format(monthly) + "/月" : Loan.AgreedInterest is { } agreed ? "约定 " + Money.Format(agreed) : Loan.AnnualRate.ToString("0.######", CultureInfo.InvariantCulture) + "%";
    public string Start => Loan.Start;
    public string? ArchivedOn => Loan.ArchivedOn;
}
internal sealed record DueItem(LoanSnapshot Snapshot, Installment Row)
{
    public Loan Loan => Snapshot.Loan;
    public string On => Snapshot.Date;
    public string Number => Row.Number == 0 ? "随时还本" : "第 " + Row.Number + " 期";
    public string Person => Loan.Person;
    public string Date => Loan.IsOnDemand && (!Loan.MonthlyOnDemand || Row.Number == 0) ? "未指定" : Loan.DueDate(Row);
    public string Principal => Money.Format(Row.Principal);
    public string Interest => Money.Format(Row.Interest);
    public string Unpaid => Money.Format(Snapshot.Outstanding(Row).Principal + Snapshot.Outstanding(Row).Interest);
    public string State => Loan.AssumedPaid(Row, On) ? (Loan.Direction == Kinds.Lent ? "默认已收" : "默认已还") : Snapshot.Outstanding(Row) == (0L, 0L) ? "已结清" : Loan.Receipt(Row.Number)?.DeferredDate is not null ? "已延期" : string.CompareOrdinal(Date, On) < 0 && Row.Number != 0 ? "待核对 / 逾期" : "待收付";
}
public partial class MainWindow
{
    private void LoansPage(string direction)
    {
        Heading(direction, direction == Kinds.Lent ? "逐笔管理借出本金、利息、实收和延期。已到期未人工标注的期次沿用 Mac 的默认已收规则。" : "逐笔管理负债与还款计划，未发生的利息不计入本金负债。");
        var records = Ledger.Loans.Where(l => l.Owner == owner && !l.IsArchived && l.Direction == direction).OrderByDescending(l => l.Start).ToArray();
        var items = records.Select(l => new LoanItem(l, End)).ToArray();
        PageContent.Children.Add(Ui.Card("截至 " + End + " 的未结本金", Ui.Text(Money.Format(items.Sum(i => i.Snapshot.Balance.Principal)), 32, Ui.Accent), Ui.Text(records.Length + " 笔记录", 13, Ui.Muted)));
        var table = Ui.Table(items, ("往来人 / 机构", "Person", 0), ("本金", "Principal", 130), ("未结本金", "Remaining", 130), ("方式", "Method", 165), ("利息约定", "Rate", 135), ("起息日", "Start", 105));
        PageContent.Children.Add(Ui.Row(Ui.Button("＋ 新增" + direction, () => EditLoan(direction), true), Ui.Button("收付款计划", () => Forecast(direction))));
        if (direction == Kinds.Borrowed)
        {
            PageContent.Children.Add(Ui.Row(Ui.Button("＋ 个人借入", () => EditLoan(direction, personal: true)), Ui.Button("＋ 信用卡未分期余额", () => EditAsset(Kinds.Debt, creditCard: true))));
            var filter = new ComboBox { ItemsSource = new[] { "全部借入", "个人借入", "机构贷款", "信用卡分期" }, SelectedIndex = 0, Width = 170, HorizontalAlignment = HorizontalAlignment.Left, Margin = new(0, 0, 0, 14) };
            filter.SelectionChanged += (_, _) => table.ItemsSource = items.Where(i => filter.SelectedIndex == 0 || i.Kind == (string)filter.SelectedItem).ToArray();
            PageContent.Children.Add(filter);
            var cards = Ledger.Assets.Where(a => a.Owner == owner && a.CreditCardAccount is not null).Select(a => new AssetItem(a, Ledger.InMonth(a.Id, month))).ToArray();
            if (cards.Length > 0)
            {
                var cardTable = AssetTable(cards);
                PageContent.Children.Add(Ui.Card("信用卡未分期余额 · " + Money.Format(cards.Sum(c => c.Valuation?.Value ?? 0)),
                    Ui.Text("本月单独登记的欠款，与上方分期本金合并计入负债；勿重复登记同一笔欠款。", 12, Ui.Muted), cardTable,
                    Ui.Row(Ui.Button("登记 / 编辑本月", () => EditAsset(Kinds.Debt, Ui.Selected<AssetItem>(cardTable).Asset)),
                        Ui.Button("查看历史", () => AssetDetails(Ui.Selected<AssetItem>(cardTable).Asset)),
                        Ui.Button("删除本月余额", () => {
                            var card = Ui.Selected<AssetItem>(cardTable);
                            if (!Ui.Confirm(this, $"删除“{card.Name}”在 {month} 的余额？其他月份保留。")) return;
                            store.Update(l => l.DeleteMonth(card.Asset.Id, month)); Refresh();
                        }))));
            }
        }
        var counterparties = items.Where(i => i.Loan.RecognizesPrincipal(End)).GroupBy(i => i.Person.Trim()).Select(g => new {
            Person = g.Key, Principal = Money.Format(g.Sum(i => i.Snapshot.Balance.Principal)),
            Interest = Money.Format(g.Sum(i => i.Snapshot.Balance.Interest)), PaidPrincipal = Money.Format(g.Sum(i => i.Snapshot.PaidPrincipal)),
            PaidInterest = Money.Format(g.Sum(i => i.Snapshot.PaidInterest)), Paid = Money.Format(g.Sum(i => i.Snapshot.PaidTotal)) }).ToArray();
        if (counterparties.Length > 0) PageContent.Children.Add(Ui.Card("往来对象累计", Ui.Table(counterparties, ("往来人", "Person", 0), ("未结本金", "Principal", 125), (direction == Kinds.Lent ? "已产生未收利息" : "待结利息", "Interest", 135), ("已收付本金", "PaidPrincipal", 125), ("已收付利息", "PaidInterest", 125), ("累计收付", "Paid", 125))));
        PageContent.Children.Add(Ui.Card("借贷记录", table, Ui.Row(Ui.Button("查看详情与收付", () => LoanDetails(Ui.Selected<LoanItem>(table).Loan.Id)), Ui.Button("编辑合同", () => EditLoan(direction, Ui.Selected<LoanItem>(table).Loan)), Ui.Button("归档", () => SetArchived(Ui.Selected<LoanItem>(table).Loan, true)), Ui.Button("删除记录", () =>
        {
            var loan = Ui.Selected<LoanItem>(table).Loan;
            if (!Ui.Confirm(this, $"删除与“{loan.Person}”的整笔借贷及收付款历史？")) return;
            store.Update(l => l.Loans.RemoveAll(x => x.Id == loan.Id)); Refresh();
        }))));
        table.MouseDoubleClick += (_, e) => { if (table.SelectedItem is LoanItem item && e.OriginalSource is DependencyObject source && FindRow(source)) Ui.Safe(() => LoanDetails(item.Loan.Id)); };
        var history = Ledger.Loans.Where(l => l.Owner == owner && l.Direction == direction && l.IsArchived)
            .OrderByDescending(l => l.ArchivedOn).Select(l => new LoanItem(l, Day.Today)).ToArray();
        if (history.Length > 0)
        {
            var archived = Ui.Table(history, ("往来人 / 机构", "Person", 0), ("本金", "Principal", 140),
                ("归档时未结本金", "Remaining", 155), ("起息日", "Start", 128), ("归档日", "ArchivedOn", 128));
            PageContent.Children.Add(Ui.Card($"已归档 · {history.Length} 笔",
                Ui.Text("归档保留合同、附件与收付历史。所有月份的汇总和计划均排除这些记录。", 13, Ui.Muted),
                archived, Ui.Row(Ui.Button("恢复记录", () => SetArchived(Ui.Selected<LoanItem>(archived).Loan, false)))));
        }
    }
    private void SetArchived(Loan loan, bool archive)
    {
        var prompt = archive ? $"归档与“{loan.Person}”的这笔借贷？所有月份的汇总和计划将排除这笔记录。历史保留，可随时恢复。"
            : $"恢复与“{loan.Person}”的这笔借贷？将按照原合同及实际收付重新计算各月余额与计划。";
        if (!Ui.Confirm(this, prompt)) return;
        store.Update(l => l.Loans.Single(x => x.Id == loan.Id).ArchivedOn = archive ? Day.Today : null);
        Refresh();
    }
    private void EditLoan(string direction, Loan? existing = null, bool personal = false)
    {
        var form = new FormDialog(this, existing is null ? "新增" + direction : "编辑" + direction);
        var person = form.Field("往来人 / 机构", existing?.Person ?? "");
        var principal = form.Field("借贷本金（元）", Money.Input(existing?.Principal));
        var rate = form.Field(direction == Kinds.Lent ? "年利率（%，分段时为后段年利率）" : "年利率（%，最多六位小数）", (existing?.AnnualRate ?? 0).ToString(CultureInfo.InvariantCulture));
        var method = form.Choice("还款方式", Kinds.Methods, existing?.Method ?? (personal ? Kinds.LumpSum : Kinds.InterestOnly));
        var months = form.Field("总期数（1–360）", (existing?.Months ?? 12).ToString());
        var initialMonths = direction == Kinds.Lent ? form.Field("前段只收息期数（可选，后段等额本金或等额本息）", existing?.IntroductoryInterest?.Months.ToString() ?? "") : null;
        var initialRate = direction == Kinds.Lent ? form.Field("前段年利率（%，不分段请留空）", existing?.IntroductoryInterest?.AnnualRate.ToString(CultureInfo.InvariantCulture) ?? "") : null;
        var start = form.Date("起息日期", existing?.Start ?? Day.Today);
        var due = form.Date("首期日期 / 一次性结清日期", existing?.FirstDue ?? Day.AddMonths(Day.Today, 1));
        var demand = form.Toggle("随借随还（支持先息后本或一次性本息）", existing?.IsOnDemand ?? personal);
        TextBox? fee = null; CheckBox? upfront = null;
        if (direction == Kinds.Borrowed) { fee = form.Field("信用卡分期总手续费（元，普通借款留空）", Money.Input(existing?.CreditCard?.TotalFee)); upfront = form.Toggle("手续费首期一次性收取", existing?.CreditCard?.FeeUpfront == true); }
        var personalToggle = direction == Kinds.Borrowed ? form.Toggle("个人借入（向亲友借款）", existing?.IsPersonalBorrowing ?? personal) : null;
        var agreed = direction == Kinds.Borrowed ? form.Field("约定总利息（元，个人借入一次性结清；填入时年利率自动为零）", Money.Input(existing?.AgreedInterest)) : null;
        var monthly = direction == Kinds.Lent ? form.Field("每月固定利息（元，可留空；需先息后本及随借随还，年利率自动为零）", Money.Input(existing?.FixedMonthlyInterest)) : null;
        form.Add(Ui.Text("有日期的期次过期后默认已收 / 已还；人工收付优先。随借随还本金不自动结清。", 12, Ui.Muted));
        var note = form.Field("备注", existing?.Note ?? "", true);
        form.OnSave(() =>
        {
            var loan = existing is null ? new Loan { Owner = owner, Direction = direction } : LedgerJson.Clone(existing);
            loan.Person = person.Text.Trim(); loan.Principal = Money.Parse(principal.Text);
            Check.That(decimal.TryParse(rate.Text.Trim(), NumberStyles.AllowDecimalPoint, CultureInfo.InvariantCulture, out var annual), "请输入有效年利率"); loan.AnnualRate = annual;
            Check.That(int.TryParse(months.Text, out var count), "请输入有效期数"); loan.Months = count;
            loan.Method = (string)method.SelectedItem; loan.Start = FormDialog.DateText(start); loan.FirstDue = FormDialog.DateText(due); loan.OnDemand = demand.IsChecked == true; loan.Note = note.Text;
            loan.CreditCard = string.IsNullOrWhiteSpace(fee?.Text) ? null : new() { TotalFee = Money.Parse(fee.Text), FeeUpfront = upfront?.IsChecked == true };
            loan.PersonalBorrowing = personalToggle?.IsChecked == true;
            loan.AgreedInterest = Money.Optional(agreed?.Text ?? ""); loan.FixedMonthlyInterest = Money.Optional(monthly?.Text ?? "");
            if (!string.IsNullOrWhiteSpace(initialMonths?.Text) || !string.IsNullOrWhiteSpace(initialRate?.Text))
            {
                if (!int.TryParse(initialMonths?.Text, out var term) ||
                    !decimal.TryParse(initialRate?.Text, NumberStyles.AllowDecimalPoint, CultureInfo.InvariantCulture, out var initial))
                    throw new InvalidDataException("请同时填写前段只收息期数和前段年利率，或同时留空。");
                loan.IntroductoryInterest = new() { Months = term, AnnualRate = initial };
            }
            else loan.IntroductoryInterest = null;
            if (loan.AgreedInterest is not null || loan.FixedMonthlyInterest is not null) loan.AnnualRate = 0;
            store.Update(l => { l.Loans.RemoveAll(x => x.Id == loan.Id); l.Loans.Add(loan); });
        });
        if (form.ShowDialog() == true) Refresh();
    }
    private void LoanDetails(Guid id)
    {
        var window = new Window { Owner = this, Title = "借贷详情", Width = 980, Height = 800, MinWidth = 800, MinHeight = 500, WindowStartupLocation = WindowStartupLocation.CenterOwner };
        var content = new StackPanel { Margin = new(24) }; window.Content = new ScrollViewer { Content = content, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
        void Render()
        {
            var loan = Ledger.Loans.Single(l => l.Id == id); content.Children.Clear();
            content.Children.Add(Ui.Text(loan.Person + " · " + loan.Direction, 26));
            content.Children.Add(Ui.Text($"本金 {Money.Format(loan.Principal)}    当前未结本金 {Money.Format(loan.Remaining(Day.Today))}    {loan.Method}", 14, Ui.Muted));
            content.Children.Add(Ui.Text(loan.Note, 13, Ui.Muted));
            content.Children.Add(Ui.Row(Ui.Button("编辑合同", () => { EditLoan(loan.Direction, loan); Render(); }), Ui.Button("添加图片附件", () => { AddLoanAttachment(id); Render(); })));
            var snapshot = new LoanSnapshot(loan, Day.Today);
            content.Children.Add(Ui.Card("累计收付", Ui.Text($"本金 {Money.Format(snapshot.PaidPrincipal)}    利息 / 手续费 {Money.Format(snapshot.PaidInterest)}    合计 {Money.Format(snapshot.PaidTotal)}"), Ui.Text($"未结本金 {Money.Format(snapshot.Balance.Principal)}    {(loan.Direction == Kinds.Lent ? "已产生未收利息" : "待结利息")} {Money.Format(snapshot.Balance.Interest)}", 13, Ui.Muted)));
            var schedule = Ui.Table(snapshot.Schedule.Select(r => new DueItem(snapshot, r)).ToArray(), ("期次", "Number", 85), ("到期日", "Date", 105), ("本金", "Principal", 135), ("利息 / 手续费", "Interest", 135), ("未收付", "Unpaid", 130), ("状态", "State", 0));
            var actions = Ui.Row(Ui.Button("记录收付款", () => { EditPayment(loan, Ui.Selected<DueItem>(schedule).Row); Render(); }));
            if (loan.Direction == Kinds.Lent) actions.Children.Add(Ui.Button("收款状态 / 延期", () => { EditReceipt(loan, Ui.Selected<DueItem>(schedule).Row); Render(); }));
            content.Children.Add(Ui.Card("收付款计划 · 截至今天", schedule, actions));
            var payments = Ui.Table(loan.Payments.OrderByDescending(p => p.Date).Select(p => new PaymentItem(p)).ToArray(), ("期次", "Number", 85), ("实际日期", "Date", 130), ("本金", "Principal", 145), ("利息", "Interest", 0));
            content.Children.Add(Ui.Card("实际收付款历史", payments, Ui.Row(Ui.Button("编辑收付款", () => { var p = Ui.Selected<PaymentItem>(payments).Payment; EditPayment(loan, loan.Schedule().Single(r => r.Number == p.Installment), p); Render(); }), Ui.Button("删除收付款", () =>
            {
                var payment = Ui.Selected<PaymentItem>(payments).Payment;
                if (!Ui.Confirm(window, "删除这笔实际收付款记录？")) return;
                store.Update(l => l.Loans.Single(x => x.Id == id).Payments.RemoveAll(p => p.Id == payment.Id)); Render();
            }))));
            var receiptNotes = (loan.Receipts ?? []).Where(r => !string.IsNullOrWhiteSpace(r.Note)).Select(r => Ui.Text($"第 {r.Installment} 期：{r.Note}", 13, Ui.Muted)).ToArray();
            if (receiptNotes.Length > 0) content.Children.Add(Ui.Card("收款备注", receiptNotes));
            foreach (var source in (loan.AttachmentSources ?? []).Concat((loan.Receipts ?? []).SelectMany(r => r.AttachmentSources)).Distinct())
                content.Children.Add(Ui.Row(Ui.Button("查看图片附件 · " + source[..8], () => PreviewImage(store.SourcePath(source)))));
        }
        Render(); window.ShowDialog(); Refresh();
    }
    private sealed record PaymentItem(Payment Payment)
    {
        public string Number => Payment.Installment == 0 ? "随时还本" : Payment.Installment.ToString();
        public string Date => Payment.Date; public string Principal => Money.Format(Payment.Principal); public string Interest => Money.Format(Payment.Interest);
    }
    private void EditPayment(Loan loan, Installment row, Payment? existing = null)
    {
        var form = new FormDialog(this, loan.Direction == Kinds.Lent ? "记录实收" : "记录实付");
        var actual = loan.Payments.Where(p => p.Installment == row.Number && p.Id != existing?.Id).ToArray();
        var date = form.Date("实际收付日期", existing?.Date ?? Day.Today);
        var principal = form.Field("本金（元）", Money.Input(existing?.Principal ?? row.Principal - actual.Sum(p => p.Principal)));
        var interest = form.Field("利息 / 手续费（元）", Money.Input(existing?.Interest ?? row.Interest - actual.Sum(p => p.Interest)));
        form.Add(Ui.Text("请填写实际发生的金额。部分收付款可以多次登记。", 13, Ui.Muted));
        form.OnSave(() =>
        {
            var payment = existing is null ? new Payment { Installment = row.Number } : LedgerJson.Clone(existing);
            payment.Date = FormDialog.DateText(date); payment.Principal = Money.Parse(principal.Text); payment.Interest = Money.Parse(interest.Text);
            Check.That(string.CompareOrdinal(payment.Date, Day.Today) <= 0, "实际收付日期不能晚于今天");
            store.Update(l => { var target = l.Loans.Single(x => x.Id == loan.Id); target.Payments.RemoveAll(p => p.Id == payment.Id); target.Payments.Add(payment); });
        }); form.ShowDialog();
    }
    private void EditReceipt(Loan loan, Installment row)
    {
        Check.That(row.Number > 0, "随时还本请使用“记录收付款”登记实际归还本金。");
        var old = loan.Receipt(row.Number);
        var form = new FormDialog(this, "第 " + row.Number + " 期收款状态");
        var received = form.Toggle("本期已全部收到", old?.Received == true);
        var date = form.Date("实际收款日期（已收时必填）", old?.ReceivedDate ?? Day.Today);
        var deferred = form.Field("延期日期（yyyy-MM-dd，可留空）", old?.DeferredDate ?? "");
        var note = form.Field("备注", old?.Note ?? "", true);
        form.Add(Ui.Text("关闭“已全部收到”并保存，可将默认已收改为未收；未收状态不会自动到期。", 13, Ui.Muted));
        form.OnSave(() =>
        {
            var receipt = old is null ? new LentReceipt { Installment = row.Number } : LedgerJson.Clone(old);
            receipt.Received = received.IsChecked == true; receipt.ReceivedDate = receipt.Received ? FormDialog.DateText(date) : null;
            receipt.DeferredDate = string.IsNullOrWhiteSpace(deferred.Text) ? null : deferred.Text.Trim(); receipt.Note = note.Text;
            if (receipt.Received) receipt.ReminderAt = null;
            Check.That(receipt.ReceivedDate is null || string.CompareOrdinal(receipt.ReceivedDate, Day.Today) <= 0, "实际收款日期不能晚于今天");
            store.Update(l => { var target = l.Loans.Single(x => x.Id == loan.Id); target.Receipts ??= []; target.Receipts.RemoveAll(r => r.Installment == row.Number); target.Receipts.Add(receipt); });
        }); form.ShowDialog();
    }
    private void AddLoanAttachment(Guid loan)
    {
        var dialog = new OpenFileDialog { Filter = "图片|*.png;*.jpg;*.jpeg;*.bmp", Multiselect = true };
        if (dialog.ShowDialog(this) != true) return;
        var images = dialog.FileNames.Select(ImageImport.Read).ToArray();
        store.Update(l =>
        {
            var target = l.Loans.Single(x => x.Id == loan); target.AttachmentSources ??= [];
            foreach (var image in images) { if (!l.Sources.Any(s => s.Id == image.Source.Id)) l.Sources.Add(image.Source); if (!target.AttachmentSources.Contains(image.Source.Id)) target.AttachmentSources.Add(image.Source.Id); }
        }, images.GroupBy(i => i.Source.File).ToDictionary(g => g.Key, g => g.First().Bytes));
    }
    private void Forecast(string direction)
    {
        var window = new Window { Owner = this, Title = direction + "计划", Width = 960, Height = 720, WindowStartupLocation = WindowStartupLocation.CenterOwner };
        var content = new StackPanel { Margin = new(24) }; window.Content = content;
        content.Children.Add(Ui.Text(direction + "收付款计划", 24));
        content.Children.Add(Ui.Text("按当前合同与已登记收付计算；随借随还本金没有固定到期日，另列在合同详情中。", 13, Ui.Muted));
        var range = new ComboBox { ItemsSource = new[] { "本月及下月", "未来 12 个月", "全部计划" }, SelectedIndex = 0, Width = 180, HorizontalAlignment = HorizontalAlignment.Left, Margin = new(0, 10, 0, 20) }; content.Children.Add(range);
        var table = Ui.Table(Array.Empty<DueItem>(), ("往来人", "Person", 0), ("期次", "Number", 90), ("到期日", "Date", 115), ("本金", "Principal", 135), ("利息", "Interest", 135), ("未收付", "Unpaid", 135)); table.MaxHeight = 480; content.Children.Add(table);
        void Render()
        {
            var until = range.SelectedIndex == 2 ? "9999-12-31" : Day.MonthEnd(Day.AddMonths(Day.Today[..7] + "-01", range.SelectedIndex == 0 ? 1 : 11)[..7]);
            table.ItemsSource = Ledger.Loans.Where(l => l.Owner == owner && l.Direction == direction && l.RecognizesPrincipal(Day.Today)).SelectMany(l => { var snapshot = new LoanSnapshot(l, Day.Today); return snapshot.Pending.Where(r => !r.Unscheduled).Select(r => new DueItem(snapshot, r.Installment)); }).Where(r => string.CompareOrdinal(r.Date, until) <= 0 && r.Snapshot.Outstanding(r.Row) != (0L, 0L)).OrderBy(r => r.Date).ToArray();
        }
        range.SelectionChanged += (_, _) => Render(); Render(); window.ShowDialog();
    }
}
