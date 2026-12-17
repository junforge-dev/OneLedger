using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;

namespace OneLedger.Windows;

// Keep monitor origins in device pixels, including negative coordinates and
// displays with different scaling. WPF size constraints are in logical units.
internal static class WindowPlacement
{
    [StructLayout(LayoutKind.Sequential)]
    internal struct Frame
    {
        public int Left, Top, Right, Bottom;
        public readonly int Width => Right - Left;
        public readonly int Height => Bottom - Top;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct MonitorInfo
    {
        public int Size;
        public Frame Screen, Work;
        public uint Flags;
    }

    [DllImport("user32.dll")]
    private static extern IntPtr MonitorFromWindow(IntPtr window, uint flags);
    [DllImport("user32.dll")]
    private static extern bool GetMonitorInfoW(IntPtr monitor, ref MonitorInfo info);
    [DllImport("user32.dll")]
    private static extern bool GetWindowRect(IntPtr window, out Frame frame);
    [DllImport("user32.dll")]
    private static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int width, int height, uint flags);

    private static IntPtr Handle(Window window) => new WindowInteropHelper(window).Handle;

    internal static bool Read(Window window, out Frame screen, out Frame work, out Frame frame)
    {
        var handle = Handle(window);
        var info = new MonitorInfo { Size = Marshal.SizeOf<MonitorInfo>() };
        screen = work = frame = default;
        const uint nearest = 2;
        if (handle == IntPtr.Zero || !GetMonitorInfoW(MonitorFromWindow(handle, nearest), ref info) ||
            !GetWindowRect(handle, out frame) || info.Work.Width <= 0 || info.Work.Height <= 0) return false;
        screen = info.Screen;
        work = info.Work;
        return true;
    }

    internal static bool Place(Window window, Frame frame)
    {
        const uint noZOrder = 0x0004, noActivate = 0x0010;
        return SetWindowPos(Handle(window), IntPtr.Zero, frame.Left, frame.Top, frame.Width, frame.Height, noZOrder | noActivate);
    }

    internal static void FitOnOpen(object? sender, EventArgs e)
    {
        if (sender is not Window window || !Read(window, out _, out var work, out var frame)) return;
        var dpi = VisualTreeHelper.GetDpi(window);
        double width = Math.Floor(work.Width / dpi.DpiScaleX);
        double height = Math.Floor(work.Height / dpi.DpiScaleY);
        if (width <= 0 || height <= 0) return;
        // Windows may already have capped the HWND while leaving WPF's
        // requested size and centered origin outside the usable desktop.
        if (window.Width > width || window.Height > height || frame.Width > work.Width || frame.Height > work.Height)
        {
            window.MinWidth = Math.Min(window.MinWidth, width);
            window.MinHeight = Math.Min(window.MinHeight, height);
            window.Width = Math.Clamp(window.Width, window.MinWidth, Math.Max(window.MinWidth, width - 24));
            window.Height = Math.Clamp(window.Height, window.MinHeight, Math.Max(window.MinHeight, height - 24));
            window.Left = work.Left / dpi.DpiScaleX + (width - window.Width) / 2;
            window.Top = work.Top / dpi.DpiScaleY + (height - window.Height) / 2;
        }
        else
        {
            if (frame.Left < work.Left || frame.Right > work.Right)
                window.Left = Math.Clamp(frame.Left, work.Left, work.Right - frame.Width) / dpi.DpiScaleX;
            if (frame.Top < work.Top || frame.Bottom > work.Bottom)
                window.Top = Math.Clamp(frame.Top, work.Top, work.Bottom - frame.Height) / dpi.DpiScaleY;
        }
    }
}
