using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using DesktopImprovements.Interop;
using DesktopImprovements.Models;
using Microsoft.UI.Dispatching;

namespace DesktopImprovements.Services;

/// <summary>
/// Focus-follows-mouse for Windows, sharing the Rust decision engine with macOS.
/// A 16 ms dispatcher timer feeds pointer movement into the engine; Win32 is
/// only touched for hit-testing and for the actual activation.
/// </summary>
public sealed class FocusEngine : IDisposable
{
    private const uint GA_ROOT = 2;

    [StructLayout(LayoutKind.Sequential)]
    private struct Point
    {
        public int X;
        public int Y;
    }

    [DllImport("user32.dll")]
    private static extern bool GetCursorPos(out Point point);

    [DllImport("user32.dll")]
    private static extern IntPtr WindowFromPoint(Point point);

    [DllImport("user32.dll")]
    private static extern IntPtr GetAncestor(IntPtr window, uint flags);

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr window, out uint processId);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetWindowText(IntPtr window, StringBuilder text, int maxCount);

    [DllImport("user32.dll")]
    private static extern bool SetForegroundWindow(IntPtr window);

    [DllImport("user32.dll")]
    private static extern bool BringWindowToTop(IntPtr window);

    [DllImport("user32.dll")]
    private static extern IntPtr SetFocus(IntPtr window);

    [DllImport("user32.dll")]
    private static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    private static extern bool AttachThreadInput(uint attach, uint attachTo, bool doAttach);

    [DllImport("kernel32.dll")]
    private static extern uint GetCurrentThreadId();

    [DllImport("user32.dll")]
    private static extern short GetAsyncKeyState(int virtualKey);

    private const int VK_LBUTTON = 0x01;

    private sealed class HoverWindow
    {
        public int Pid { get; set; }
        public uint WindowId { get; set; }
        public string BundleId { get; set; } = "";
        public string Title { get; set; } = "";
    }

    private readonly DispatcherQueueTimer _timer;
    private readonly IntPtr _state;
    private readonly long _startedAt = Stopwatch.GetTimestamp();
    private Point _lastPoint;
    private bool _hasLastPoint;
    private bool _leftButtonWasDown;
    private bool _disposed;

    public FocusEngine(string focusConfigJson)
    {
        _state = CoreInterop.FocusNew(focusConfigJson);
        _timer = DispatcherQueue.GetForCurrentThread().CreateTimer();
        _timer.Interval = TimeSpan.FromMilliseconds(16);
        _timer.Tick += (_, _) => Poll();
        _timer.Start();
    }

    public bool IsRunning => !_disposed && _state != IntPtr.Zero;

    public void Apply(string focusConfigJson)
    {
        if (_state != IntPtr.Zero)
        {
            CoreInterop.FocusSetConfig(_state, focusConfigJson);
        }
    }

    private void Poll()
    {
        if (_state == IntPtr.Zero || !GetCursorPos(out var point))
        {
            return;
        }

        var window = GetAncestor(WindowFromPoint(point), GA_ROOT);
        var hitJson = window == IntPtr.Zero ? "null" : JsonSerializer.Serialize(
            Describe(window),
            AppConfig.JsonOptions);

        var now = (ulong)((Stopwatch.GetTimestamp() - _startedAt) * 1000 / Stopwatch.Frequency);
        var moved = !_hasLastPoint || point.X != _lastPoint.X || point.Y != _lastPoint.Y;
        _lastPoint = point;
        _hasLastPoint = true;

        var leftDown = (GetAsyncKeyState(VK_LBUTTON) & 0x8000) != 0;
        var clicked = leftDown && !_leftButtonWasDown;
        _leftButtonWasDown = leftDown;

        var raw = clicked
            ? CoreInterop.FocusMouseDown(_state, now, hitJson)
            : moved
                ? CoreInterop.FocusMouseMove(_state, point.X, point.Y, now, hitJson)
                : CoreInterop.FocusTick(_state, now, hitJson);

        if (raw.Contains("\"action\":\"activate\"", StringComparison.Ordinal))
        {
            Activate(window);
        }
    }

    private static HoverWindow Describe(IntPtr window)
    {
        GetWindowThreadProcessId(window, out var pid);
        var title = new StringBuilder(512);
        GetWindowText(window, title, title.Capacity);

        var processName = "";
        try
        {
            processName = Process.GetProcessById((int)pid).ProcessName;
        }
        catch (ArgumentException)
        {
            // The process exited between hit-testing and description.
        }

        return new HoverWindow
        {
            Pid = (int)pid,
            WindowId = unchecked((uint)window.ToInt64()),
            BundleId = processName,
            Title = title.ToString(),
        };
    }

    private static void Activate(IntPtr window)
    {
        if (window == IntPtr.Zero)
        {
            return;
        }

        var foreground = GetForegroundWindow();
        var foregroundThread = GetWindowThreadProcessId(foreground, out _);
        var currentThread = GetCurrentThreadId();
        var attached = foregroundThread != currentThread &&
                       AttachThreadInput(currentThread, foregroundThread, true);
        try
        {
            BringWindowToTop(window);
            SetForegroundWindow(window);
            SetFocus(window);
        }
        finally
        {
            if (attached)
            {
                AttachThreadInput(currentThread, foregroundThread, false);
            }
        }
    }

    public void Dispose()
    {
        if (_disposed)
        {
            return;
        }
        _disposed = true;
        _timer.Stop();
        if (_state != IntPtr.Zero)
        {
            CoreInterop.FocusFree(_state);
        }
    }
}
