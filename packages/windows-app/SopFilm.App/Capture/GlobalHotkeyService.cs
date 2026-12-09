using System;
using System.Windows;
using System.Windows.Interop;
using SopFilm.App.Native;

namespace SopFilm.App.Capture;

/// <summary>
/// Registers system-wide hotkey Alt+Shift+R via Win32 RegisterHotKey on a WPF window's HWND.
/// </summary>
internal sealed class GlobalHotkeyService : IDisposable
{
    private const int ToggleRecordingHotkeyId = 0x50F1;

    private HwndSource? _hwndSource;
    private IntPtr _hwnd = IntPtr.Zero;
    private bool _registered;
    private bool _disposed;

    public event Action? HotkeyPressed;

    public bool Register(Window hostWindow)
    {
        if (_disposed)
        {
            return false;
        }

        Unregister();

        WindowInteropHelper helper = new(hostWindow);
        IntPtr hwnd = helper.Handle;
        if (hwnd == IntPtr.Zero)
        {
            hwnd = helper.EnsureHandle();
        }

        _hwnd = hwnd;
        _hwndSource = HwndSource.FromHwnd(hwnd);
        _hwndSource?.AddHook(WndProc);

        uint modifiers = Win32Native.MOD_ALT | Win32Native.MOD_SHIFT | Win32Native.MOD_NOREPEAT;
        _registered = Win32Native.RegisterHotKey(hwnd, ToggleRecordingHotkeyId, modifiers, Win32Native.VK_R);
        return _registered;
    }

    public void Unregister()
    {
        if (_hwndSource is not null)
        {
            _hwndSource.RemoveHook(WndProc);
            _hwndSource = null;
        }

        if (_registered && _hwnd != IntPtr.Zero)
        {
            Win32Native.UnregisterHotKey(_hwnd, ToggleRecordingHotkeyId);
            _registered = false;
        }

        _hwnd = IntPtr.Zero;
    }

    private IntPtr WndProc(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
    {
        if (msg == Win32Native.WM_HOTKEY && wParam.ToInt32() == ToggleRecordingHotkeyId)
        {
            handled = true;
            HotkeyPressed?.Invoke();
        }

        return IntPtr.Zero;
    }

    public void Dispose()
    {
        if (_disposed)
        {
            return;
        }

        _disposed = true;
        Unregister();
    }
}
