using System;
using System.Collections.Generic;
using System.Diagnostics;
using Gdi = System.Drawing;
using SopFilm.App.Native;
using SopFilm.Core;

namespace SopFilm.App.Capture;

public sealed class CapturedStepItem : IDisposable
{
    public SopStepEvent Step { get; }
    public Gdi.Bitmap FrameBitmap { get; }

    public CapturedStepItem(SopStepEvent step, Gdi.Bitmap frameBitmap)
    {
        Step = step;
        FrameBitmap = frameBitmap;
    }

    public void Dispose() => FrameBitmap.Dispose();
}

/// <summary>
/// Orchestrates ring-buffer screen capture, global mouse hook, and UIAutomation inspection
/// to produce normalized SopStepEvent + pre-click Bitmap records.
/// </summary>
internal sealed class WindowsCaptureSession : IDisposable
{
    private readonly FrameRingBuffer _ringBuffer = new(capacity: 6, intervalMs: 160);
    private readonly GlobalMouseHook _mouseHook = new();
    private int _stepCounter;
    private bool _isRecording;
    private bool _disposed;

    public event Action<CapturedStepItem>? StepCaptured;

    public WindowsCaptureSession()
    {
        _mouseHook.GestureCaptured += HandleGesture;
    }

    public bool IsRecording => _isRecording;

    public bool Start(int initialStepCount = 0)
    {
        if (_disposed || _isRecording)
        {
            return _isRecording;
        }

        _stepCounter = initialStepCount;
        _ringBuffer.Start();
        bool installed = _mouseHook.Install();
        if (!installed)
        {
            _ringBuffer.Stop();
            return false;
        }

        _isRecording = true;
        return true;
    }

    public void Stop()
    {
        if (!_isRecording)
        {
            return;
        }

        _isRecording = false;
        _mouseHook.Uninstall();
        _ringBuffer.Stop();
    }

    private void HandleGesture(PointerGestureEvent gesture)
    {
        if (!_isRecording)
        {
            return;
        }

        CapturedScreenFrame preFrame = _ringBuffer.CaptureOrGetPreClickFrame(gesture.StartX, gesture.StartY);
        RectD monitorBounds = new(
            preFrame.MonitorBoundsPx.Left,
            preFrame.MonitorBoundsPx.Top,
            preFrame.MonitorBoundsPx.Width,
            preFrame.MonitorBoundsPx.Height);

        double scaleFactor = Win32Native.GetMonitorScaleFactor(gesture.StartX, gesture.StartY);
        WindowContext winCtx = ResolveWindowContext(gesture.StartX, gesture.StartY, monitorBounds);
        UiInspectionResult uia = UiAutomationInspector.InspectAt(gesture.StartX, gesture.StartY);

        RectD targetPx = uia.TargetRectPx ?? new RectD(gesture.StartX - 60, gesture.StartY - 22, 120, 44);
        RectD targetNorm = CoordinateNormalizer.NormalizeRect(targetPx, monitorBounds, clampToUnit: true);
        PointD pointerNorm = CoordinateNormalizer.NormalizePoint(new PointD(gesture.StartX, gesture.StartY), monitorBounds, clampToUnit: true);
        PointD? dragEndNorm = gesture.EndX.HasValue && gesture.EndY.HasValue
            ? CoordinateNormalizer.NormalizePoint(new PointD(gesture.EndX.Value, gesture.EndY.Value), monitorBounds, clampToUnit: true)
            : null;

        List<RectD> siblingsNorm = new(uia.SiblingRectsPx.Count);
        foreach (RectD s in uia.SiblingRectsPx)
        {
            siblingsNorm.Add(CoordinateNormalizer.NormalizeRect(s, monitorBounds, clampToUnit: true));
        }

        List<RecognizedTextBox> textBoxesNorm = new(uia.ExposedTextBoxesPx.Count);
        foreach (RecognizedTextBox tb in uia.ExposedTextBoxesPx)
        {
            textBoxesNorm.Add(new RecognizedTextBox(tb.Text, CoordinateNormalizer.NormalizeRect(tb.RectNorm, monitorBounds, clampToUnit: true)));
        }

        List<RectD> secureRectsNorm = new(uia.SecureFieldRectsPx.Count);
        foreach (RectD sr in uia.SecureFieldRectsPx)
        {
            secureRectsNorm.Add(CoordinateNormalizer.NormalizeRect(sr, monitorBounds, clampToUnit: true));
        }

        List<SensitiveRegion> sensitiveRegions = SensitiveDetector.DetectRegions(
            textBoxesNorm,
            targetNorm,
            uia.Semantics.IsSecureField,
            secureRectsNorm);

        int index = System.Threading.Interlocked.Increment(ref _stepCounter);
        SopStepEvent step = new()
        {
            Index = index,
            TimestampMs = gesture.TimestampMs,
            Gesture = gesture.Gesture,
            Modifiers = gesture.Modifiers,
            FramePrePath = $"capture://step-{index}",
            FrameSizePx = new SizeD(preFrame.Bitmap.Width, preFrame.Bitmap.Height),
            ScaleFactor = scaleFactor,
            WindowContext = winCtx,
            PointerNorm = pointerNorm,
            DragEndNorm = dragEndNorm,
            TargetRectNorm = new NormalizedTargetRect(targetNorm, uia.Source),
            SiblingRectsNorm = siblingsNorm,
            Semantics = uia.Semantics,
            SensitiveRectsNorm = sensitiveRegions
        };

        StepCaptured?.Invoke(new CapturedStepItem(step, preFrame.Bitmap));
    }

    private static WindowContext ResolveWindowContext(int screenX, int screenY, RectD monitorBounds)
    {
        IntPtr hitHwnd = Win32Native.WindowFromPoint(new Win32Native.POINT { X = screenX, Y = screenY });
        IntPtr rootHwnd = hitHwnd != IntPtr.Zero ? Win32Native.GetAncestor(hitHwnd, Win32Native.GA_ROOT) : IntPtr.Zero;
        if (rootHwnd == IntPtr.Zero)
        {
            rootHwnd = hitHwnd;
        }

        string appName = "Windows 应用";
        string processName = string.Empty;
        string title = Win32Native.ReadWindowTitle(rootHwnd);

        if (rootHwnd != IntPtr.Zero)
        {
            _ = Win32Native.GetWindowThreadProcessId(rootHwnd, out uint pid);
            if (pid > 0)
            {
                try
                {
                    using Process proc = Process.GetProcessById((int)pid);
                    processName = proc.ProcessName;
                    appName = !string.IsNullOrWhiteSpace(proc.MainModule?.FileVersionInfo.FileDescription)
                        ? proc.MainModule.FileVersionInfo.FileDescription.Trim()
                        : proc.ProcessName;
                }
                catch
                {
                    // Protected/elevated process; keep fallback appName.
                }
            }
        }

        RectD winBoundsNorm = new(0.0, 0.0, 1.0, 1.0);
        if (Win32Native.TryGetEffectiveWindowBounds(rootHwnd, out Win32Native.RECT winRect))
        {
            RectD rectPx = new(winRect.Left, winRect.Top, winRect.Width, winRect.Height);
            RectD clipped = rectPx.Intersect(monitorBounds);
            if (!clipped.IsEmpty && clipped.Width >= 64 && clipped.Height >= 64)
            {
                winBoundsNorm = CoordinateNormalizer.NormalizeRect(clipped, monitorBounds, clampToUnit: true);
            }
        }

        return new WindowContext(appName, processName, title, winBoundsNorm);
    }

    public void Dispose()
    {
        if (_disposed)
        {
            return;
        }

        _disposed = true;
        Stop();
        _mouseHook.GestureCaptured -= HandleGesture;
        _mouseHook.Dispose();
        _ringBuffer.Dispose();
    }
}
