using System;
using System.Collections.Generic;
using System.Threading;
using System.Threading.Tasks;
using Gdi = System.Drawing;
using GdiImaging = System.Drawing.Imaging;
using WinForms = System.Windows.Forms;

namespace SopFilm.App.Capture;

internal sealed record CapturedScreenFrame(
    Gdi.Bitmap Bitmap,
    Gdi.Rectangle MonitorBoundsPx,
    long TimestampMs);

/// <summary>
/// Bounded thread-safe ring buffer continuously capturing pre-click frames
/// of the monitor under the cursor so click events grab the crisp UI state
/// immediately before the click triggers navigation or popup dismissal.
/// </summary>
internal sealed class FrameRingBuffer : IDisposable
{
    private readonly int _capacity;
    private readonly int _intervalMs;
    private readonly object _sync = new();
    private readonly Queue<CapturedScreenFrame> _frames = new();
    private CancellationTokenSource? _cts;
    private Task? _loopTask;
    private bool _disposed;

    public FrameRingBuffer(int capacity = 6, int intervalMs = 160)
    {
        _capacity = Math.Max(capacity, 2);
        _intervalMs = Math.Max(intervalMs, 80);
    }

    public void Start()
    {
        lock (_sync)
        {
            if (_disposed || _cts is not null)
            {
                return;
            }

            _cts = new CancellationTokenSource();
            CancellationToken token = _cts.Token;
            _loopTask = Task.Run(() => CaptureLoopAsync(token), token);
        }
    }

    public void Stop()
    {
        CancellationTokenSource? cts;
        lock (_sync)
        {
            cts = _cts;
            _cts = null;
        }

        if (cts is not null)
        {
            try
            {
                cts.Cancel();
            }
            catch
            {
                // Ignore cancellation race.
            }
            finally
            {
                cts.Dispose();
            }
        }

        ClearFrames();
    }

    public CapturedScreenFrame CaptureOrGetPreClickFrame(int screenX, int screenY)
    {
        WinForms.Screen screen = WinForms.Screen.FromPoint(new Gdi.Point(screenX, screenY));
        Gdi.Rectangle bounds = screen.Bounds;
        long nowMs = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();

        lock (_sync)
        {
            CapturedScreenFrame? best = null;
            foreach (CapturedScreenFrame frame in _frames)
            {
                if (frame.MonitorBoundsPx == bounds && nowMs - frame.TimestampMs <= 1200)
                {
                    best = frame;
                }
            }

            if (best is not null)
            {
                return new CapturedScreenFrame(
                    (Gdi.Bitmap)best.Bitmap.Clone(),
                    best.MonitorBoundsPx,
                    best.TimestampMs);
            }
        }

        return CaptureMonitorNow(bounds);
    }

    private async Task CaptureLoopAsync(CancellationToken token)
    {
        while (!token.IsCancellationRequested)
        {
            try
            {
                Gdi.Point cursor = WinForms.Cursor.Position;
                Gdi.Rectangle bounds = WinForms.Screen.FromPoint(cursor).Bounds;
                CapturedScreenFrame captured = CaptureMonitorNow(bounds);

                lock (_sync)
                {
                    if (_disposed || token.IsCancellationRequested)
                    {
                        captured.Bitmap.Dispose();
                        break;
                    }

                    _frames.Enqueue(captured);
                    while (_frames.Count > _capacity)
                    {
                        CapturedScreenFrame evicted = _frames.Dequeue();
                        evicted.Bitmap.Dispose();
                    }
                }
            }
            catch
            {
                // Transient desktop lock / UAC secure desktop; keep polling cleanly.
            }

            try
            {
                await Task.Delay(_intervalMs, token).ConfigureAwait(false);
            }
            catch (OperationCanceledException)
            {
                break;
            }
        }
    }

    public static CapturedScreenFrame CaptureMonitorNow(Gdi.Rectangle bounds)
    {
        int w = Math.Max(bounds.Width, 1);
        int h = Math.Max(bounds.Height, 1);
        Gdi.Bitmap bmp = new(w, h, GdiImaging.PixelFormat.Format32bppArgb);
        using (Gdi.Graphics g = Gdi.Graphics.FromImage(bmp))
        {
            g.CopyFromScreen(bounds.Left, bounds.Top, 0, 0, new Gdi.Size(w, h), Gdi.CopyPixelOperation.SourceCopy);
        }

        return new CapturedScreenFrame(bmp, bounds, DateTimeOffset.UtcNow.ToUnixTimeMilliseconds());
    }

    private void ClearFrames()
    {
        lock (_sync)
        {
            while (_frames.Count > 0)
            {
                _frames.Dequeue().Bitmap.Dispose();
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
        Stop();
    }
}
