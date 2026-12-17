using System.Windows;
using System.Windows.Automation;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;

namespace OneLedger.Windows;

public partial class MainWindow
{
    private sealed record WindowSnapshot(WindowPlacement.Frame Frame, WindowState State, WindowStyle Style, ResizeMode Resize);
    private WindowSnapshot? beforeFullScreen;

    protected override void OnSourceInitialized(EventArgs e)
    {
        base.OnSourceInitialized(e);
        WindowPlacement.FitOnOpen(this, e);
        if (PresentationSource.FromVisual(this) is HwndSource source) source.AddHook(DisplayChanged);
    }

    private IntPtr DisplayChanged(IntPtr hwnd, int message, IntPtr wParam, IntPtr lParam, ref bool handled)
    {
        const int displayChange = 0x007e, dpiChanged = 0x02e0;
        if (message is displayChange or dpiChanged && beforeFullScreen != null)
        {
            Dispatcher.InvokeAsync(() =>
            {
                if (beforeFullScreen != null && WindowState != WindowState.Minimized &&
                    WindowPlacement.Read(this, out var screen, out _, out _))
                    WindowPlacement.Place(this, screen);
            }, DispatcherPriority.Loaded);
        }
        return IntPtr.Zero;
    }

    protected override void OnKeyDown(KeyEventArgs e)
    {
        base.OnKeyDown(e);
        // Use the bubbling event so an open combo box can consume Escape first.
        if (e.Handled || Keyboard.Modifiers != ModifierKeys.None ||
            (e.Key != Key.F11 && !(e.Key == Key.Escape && beforeFullScreen != null))) return;
        e.Handled = true;
        if (!e.IsRepeat) ToggleFullScreen();
    }

    private void FullScreen_Click(object sender, RoutedEventArgs e) => ToggleFullScreen();

    private void ToggleFullScreen()
    {
        if (WindowState == WindowState.Minimized) return;
        if (beforeFullScreen is null)
        {
            if (!WindowPlacement.Read(this, out var screen, out _, out _)) return;
            var state = WindowState;
            // Preserve the ordinary frame even when entering from maximized.
            WindowState = WindowState.Normal;
            if (!WindowPlacement.Read(this, out _, out _, out var frame))
            {
                WindowState = state;
                return;
            }
            beforeFullScreen = new(frame, state, WindowStyle, ResizeMode);
            WindowStyle = WindowStyle.None;
            ResizeMode = ResizeMode.NoResize;
            if (!WindowPlacement.Place(this, screen)) RestoreWindow();
        }
        else RestoreWindow();

        bool full = beforeFullScreen != null;
        var label = full ? "退出全屏" : "进入全屏";
        FullScreenButton.ToolTip = label + (full ? "  Esc / F11" : "  F11");
        AutomationProperties.SetName(FullScreenButton, label);
        FullScreenIcon.Data = Geometry.Parse(full
            ? "M6,1 V6 H1 M10,1 V6 H15 M1,10 H6 V15 M10,15 V10 H15"
            : "M6,1 H1 V6 M10,1 H15 V6 M1,10 V15 H6 M10,15 H15 V10");
    }

    private void RestoreWindow()
    {
        if (beforeFullScreen is not { } saved) return;
        beforeFullScreen = null;
        WindowState = WindowState.Normal;
        WindowStyle = saved.Style;
        ResizeMode = saved.Resize;
        WindowPlacement.Place(this, saved.Frame);
        // Recover the title bar if its monitor was disconnected during full screen.
        if (WindowPlacement.Read(this, out _, out var work, out var current) &&
            (current.Top < work.Top || current.Top >= work.Bottom ||
             current.Right <= work.Left || current.Left >= work.Right))
            WindowPlacement.FitOnOpen(this, EventArgs.Empty);
        WindowState = saved.State;
    }
}
