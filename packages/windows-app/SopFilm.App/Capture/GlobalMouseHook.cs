using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading.Channels;
using System.Threading.Tasks;
using SopFilm.App.Native;
using SopFilm.Core;

namespace SopFilm.App.Capture;

internal sealed record PointerGestureEvent(
    StepGesture Gesture,
    int StartX,
    int StartY,
    int? EndX,
    int? EndY,
    long TimestampMs,
    List<string> Modifiers);

/// <summary>
/// Global low-level Windows mouse hook (WH_MOUSE_LL) with non-blocking queue dispatch,
/// own-process window exclusion, and double-click / drag gesture consolidation.
/// </summary>
internal sealed class GlobalMouseHook : IDisposable
{
    private const long DoubleClickWindowMs = 360;
    private const int DoubleClickMaxDistPx = 12;
    private const int DragMinDistPx = 24;

    private readonly int _ownProcessId = Environment.ProcessId;
    private readonly Win32Native.LowLevelMouseProc _hookProc;
    private readonly Channel<RawMouseSample> _channel = Channel.CreateUnbounded<RawMouseSample>(
        new UnboundedChannelOptions { SingleReader = true, SingleWriter = false });

    private IntPtr _hookHandle = IntPtr.Zero;
    private bool _disposed;

    private RawMouseSample? _pendingLeftDown;
    private long _lastClickMs;
    private int _lastClickX;
    private int _lastClickY;

    private sealed record RawMouseSample(int Message, int X, int Y, long TimestampMs, List<string> Modifiers);

    public event Action<PointerGestureEvent>? GestureCaptured;

    public GlobalMouseHook()
    {
        // Keep delegate strongly referenced for the lifetime of the hook.
        _hookProc = HookCallback;
        _ = Task.Run(ProcessQueueAsync);
    }

    public bool IsInstalled => _hookHandle != IntPtr.Zero;

    public bool Install()
    {
        if (_disposed || _hookHandle != IntPtr.Zero)
        {
            return _hookHandle != IntPtr.Zero;
        }

        IntPtr moduleHandle = Win32Native.GetModuleHandle(null);
        _hookHandle = Win32Native.SetWindowsHookEx(Win32Native.WH_MOUSE_LL, _hookProc, moduleHandle, 0);
        return _hookHandle != IntPtr.Zero;
    }

    public void Uninstall()
    {
        if (_hookHandle != IntPtr.Zero)
        {
            Win32Native.UnhookWindowsHookEx(_hookHandle);
            _hookHandle = IntPtr.Zero;
        }
    }

    private IntPtr HookCallback(int nCode, IntPtr wParam, IntPtr lParam)
    {
        if (nCode >= 0)
        {
            int msg = wParam.ToInt32();
            if (msg is Win32Native.WM_LBUTTONDOWN or Win32Native.WM_LBUTTONUP or Win32Native.WM_RBUTTONDOWN)
            {
                Win32Native.MSLLHOOKSTRUCT hookStruct = Marshal.PtrToStructure<Win32Native.MSLLHOOKSTRUCT>(lParam);

                // Ignore clicks on our own workbench or recording HUD windows.
                if (!IsPointInOwnProcess(hookStruct.Pt))
                {
                    long nowMs = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
                    List<string> modifiers = ReadActiveModifiers();
                    _channel.Writer.TryWrite(new RawMouseSample(msg, hookStruct.Pt.X, hookStruct.Pt.Y, nowMs, modifiers));
                }
            }
        }

        return Win32Native.CallNextHookEx(_hookHandle, nCode, wParam, lParam);
    }

    private bool IsPointInOwnProcess(Win32Native.POINT pt)
    {
        IntPtr hwnd = Win32Native.WindowFromPoint(pt);
        if (hwnd == IntPtr.Zero)
        {
            return false;
        }

        _ = Win32Native.GetWindowThreadProcessId(hwnd, out uint pid);
        return pid == (uint)_ownProcessId;
    }

    private static List<string> ReadActiveModifiers()
    {
        List<string> mods = new();
        if (Win32Native.IsKeyDown(Win32Native.VK_CONTROL))
        {
            mods.Add("Ctrl");
        }

        if (Win32Native.IsKeyDown(Win32Native.VK_SHIFT))
        {
            mods.Add("Shift");
        }

        if (Win32Native.IsKeyDown(Win32Native.VK_MENU))
        {
            mods.Add("Alt");
        }

        return mods;
    }

    private async Task ProcessQueueAsync()
    {
        await foreach (RawMouseSample sample in _channel.Reader.ReadAllAsync().ConfigureAwait(false))
        {
            if (sample.Message == Win32Native.WM_RBUTTONDOWN)
            {
                Emit(new PointerGestureEvent(
                    StepGesture.RightClick,
                    sample.X,
                    sample.Y,
                    null,
                    null,
                    sample.TimestampMs,
                    sample.Modifiers));
                continue;
            }

            if (sample.Message == Win32Native.WM_LBUTTONDOWN)
            {
                _pendingLeftDown = sample;
                continue;
            }

            if (sample.Message == Win32Native.WM_LBUTTONUP && _pendingLeftDown is not null)
            {
                RawMouseSample down = _pendingLeftDown;
                _pendingLeftDown = null;

                int dx = sample.X - down.X;
                int dy = sample.Y - down.Y;
                double dist = Math.Sqrt(dx * dx + dy * dy);

                if (dist >= DragMinDistPx)
                {
                    Emit(new PointerGestureEvent(
                        StepGesture.Drag,
                        down.X,
                        down.Y,
                        sample.X,
                        sample.Y,
                        down.TimestampMs,
                        down.Modifiers));
                    _lastClickMs = 0;
                    continue;
                }

                bool isDouble = (down.TimestampMs - _lastClickMs) <= DoubleClickWindowMs
                    && Math.Abs(down.X - _lastClickX) <= DoubleClickMaxDistPx
                    && Math.Abs(down.Y - _lastClickY) <= DoubleClickMaxDistPx;

                _lastClickMs = down.TimestampMs;
                _lastClickX = down.X;
                _lastClickY = down.Y;

                Emit(new PointerGestureEvent(
                    isDouble ? StepGesture.DoubleClick : StepGesture.Click,
                    down.X,
                    down.Y,
                    null,
                    null,
                    down.TimestampMs,
                    down.Modifiers));
            }
        }
    }

    private void Emit(PointerGestureEvent evt)
    {
        try
        {
            GestureCaptured?.Invoke(evt);
        }
        catch
        {
            // Keep background worker alive regardless of subscriber errors.
        }
    }

    public void Dispose()
    {
        if (_disposed)
        {
            return;
        }

        _disposed = true;
        Uninstall();
        _channel.Writer.TryComplete();
    }
}
