using System.Windows;
using OneLedger.Core;

namespace OneLedger.Windows;

public partial class App : Application
{
    private LedgerStore? store;
    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        try
        {
            if (e.Args.Contains("--smoke-test") && string.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable("ONELEDGER_DATA_DIR")))
                throw new InvalidOperationException("Smoke tests require an isolated ONELEDGER_DATA_DIR.");
            store = new LedgerStore();
            var window = new MainWindow(store);
            MainWindow = window; window.Show();
            // A deterministic Windows-only smoke path used by CI, isolated by ONELEDGER_DATA_DIR.
            if (e.Args.Contains("--smoke-test"))
            {
                window.SmokeTest();
                var fixtureIndex = Array.IndexOf(e.Args, "--smoke-fixture");
                if (fixtureIndex >= 0 && fixtureIndex + 1 < e.Args.Length)
                {
                    store.Restore(LedgerBackup.Read(e.Args[fixtureIndex + 1]));
                    window.SmokeTest(populated: true);
                }
                Shutdown(0);
            }
        }
        catch (Exception error)
        {
            if (e.Args.Contains("--smoke-test") && Environment.GetEnvironmentVariable("ONELEDGER_DATA_DIR") is { } directory)
                File.WriteAllText(Path.Combine(directory, "smoke-error.txt"), error.ToString());
            if (!e.Args.Contains("--smoke-test")) MessageBox.Show("无法打开账本。请确认应用没有重复运行，并检查数据目录。\n\n" + error.Message, "OneLedger", MessageBoxButton.OK, MessageBoxImage.Error);
            Shutdown(1);
        }
    }
    protected override void OnExit(ExitEventArgs e) { store?.Dispose(); base.OnExit(e); }
}
