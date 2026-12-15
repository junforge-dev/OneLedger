using System.Collections.ObjectModel;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Data;
using OneLedger.Core;

namespace OneLedger.Windows;

public partial class MainWindow
{
    private void CashBalances()
    {
        var rows = new ObservableCollection<CashBalanceEntry>(Ledger.Assets.Where(a => a.Owner == owner && a.Kind == Kinds.Cash).Select(a => (a, value: Ledger.InMonth(a.Id, month))).Where(pair => pair.value is not null).Select(pair =>
        {
            var (a, value) = pair;
            return new CashBalanceEntry { AssetId = a.Id, Account = a.Account, Name = a.Name, Amount = Money.Input(value?.Value), Note = value?.UserNote ?? "", LastDate = value?.Date ?? "本月未登记" };
        }));
        var form = new FormDialog(this, "批量登记现金与存款") { Width = 920, Height = 650 };
        form.Add(Ui.Text("补入上次账户只添加账户名称。核对后填写余额或选中未变的账户填入上次余额，保存前可移除整行。", 13, Ui.Muted));
        var date = form.Date("余额日期 · " + month, End);
        var table = new DataGrid { ItemsSource = rows, IsReadOnly = false, CanUserAddRows = false, Height = 280 };
        foreach (var (label, path, width) in new[] { ("银行 / 账户", "Account", 145), ("名称（可空）", "Name", 145), ("余额（元）", "Amount", 140), ("备注", "Note", 150), ("最近记录", "LastDate", 112), ("参考余额", "Reference", 120) })
            table.Columns.Add(new DataGridTextColumn { Header = label, Binding = new Binding(path) { UpdateSourceTrigger = UpdateSourceTrigger.PropertyChanged }, Width = width, IsReadOnly = path is "LastDate" or "Reference" });
        form.Add(table);
        form.Add(Ui.Row(Ui.Button("＋ 新增账户", () => rows.Add(new())), Ui.Button("补入上次账户", () =>
        {
            table.CommitEdit(DataGridEditingUnit.Cell, true); table.CommitEdit(DataGridEditingUnit.Row, true);
            var suggestions = Ledger.CashSuggestions(owner, End, rows);
            Check.That(suggestions.Length > 0, "上次有余额的账户均已列出，或没有历史余额。");
            if (rows.Count == 1 && rows[0].IsEmpty) rows.Clear();
            foreach (var entry in suggestions) rows.Add(entry);
            table.ScrollIntoView(suggestions[0]);
        }), Ui.Button("余额未变，填入", () =>
        {
            table.CommitEdit(DataGridEditingUnit.Cell, true); table.CommitEdit(DataGridEditingUnit.Row, true);
            var entry = Ui.Selected<CashBalanceEntry>(table);
            Check.That(entry.PreviousAmount is not null && string.IsNullOrWhiteSpace(entry.Amount), "请选中已补入且余额仍为空的账户。");
            entry.Amount = Money.Input(entry.PreviousAmount);
            table.Items.Refresh();
        }), Ui.Button("从本次登记移除", () => rows.Remove(Ui.Selected<CashBalanceEntry>(table)))));
        form.OnSave(() =>
        {
            table.CommitEdit(DataGridEditingUnit.Cell, true); table.CommitEdit(DataGridEditingUnit.Row, true);
            var day = FormDialog.DateText(date); Check.That(day[..7] == month, "余额日期必须在所选月份内");
            store.Update(l => l.ApplyCashBalances(rows, owner, day));
        });
        if (rows.Count == 0) rows.Add(new());
        if (form.ShowDialog() == true) Refresh();
    }
}
