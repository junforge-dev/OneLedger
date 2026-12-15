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
        var rows = new ObservableCollection<CashBalanceEntry>(Ledger.Assets.Where(a => a.Owner == owner && a.Kind == Kinds.Cash).Select(a =>
        {
            var value = Ledger.InMonth(a.Id, month);
            return new CashBalanceEntry { AssetId = a.Id, Account = a.Account, Name = a.Name, Amount = Money.Input(value?.Value), Note = value?.UserNote ?? "", LastDate = value?.Date ?? "本月未登记" };
        }));
        var form = new FormDialog(this, "批量登记现金与存款") { Width = 920, Height = 650 };
        form.Add(Ui.Text("一次保存所有有效行。未登记的月份不带入历史余额；不更新的账户可从本次表格移除。", 13, Ui.Muted));
        var date = form.Date("余额日期 · " + month, End);
        var table = new DataGrid { ItemsSource = rows, IsReadOnly = false, CanUserAddRows = false, Height = 280 };
        foreach (var (label, path, width) in new[] { ("银行 / 账户", "Account", 180), ("名称（可空）", "Name", 145), ("余额（元）", "Amount", 140), ("备注", "Note", 190), ("登记日期", "LastDate", 120) })
            table.Columns.Add(new DataGridTextColumn { Header = label, Binding = new Binding(path) { UpdateSourceTrigger = UpdateSourceTrigger.PropertyChanged }, Width = width, IsReadOnly = path == "LastDate" });
        form.Add(table);
        form.Add(Ui.Row(Ui.Button("＋ 新增账户", () => rows.Add(new())), Ui.Button("从本次登记移除", () => rows.Remove(Ui.Selected<CashBalanceEntry>(table)))));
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
