using System;
using System.Windows;
using System.Windows.Input;
using System.Windows.Interop;
using SopFilm.App.Native;

namespace SopFilm.App.UI;

public partial class RecordingHudWindow : Window
{
    public event Action? StopRequested;

    public RecordingHudWindow()
    {
        InitializeComponent();
        SourceInitialized += OnSourceInitialized;
        Loaded += OnLoaded;
    }

    public void UpdateStepCount(int count)
    {
        StatusLabel.Text = $"录制中 · 已捕获 {count} 步";
    }

    private void OnSourceInitialized(object? sender, EventArgs e)
    {
        IntPtr hwnd = new WindowInteropHelper(this).Handle;
        if (hwnd != IntPtr.Zero)
        {
            // Exclude HUD from BitBlt / CopyFromScreen screenshots on Windows 10 2004+ / Windows 11.
            _ = Win32Native.SetWindowDisplayAffinity(hwnd, Win32Native.WDA_EXCLUDEFROMCAPTURE);
        }
    }

    private void OnLoaded(object sender, RoutedEventArgs e)
    {
        double workWidth = SystemParameters.WorkArea.Width;
        Left = SystemParameters.WorkArea.Left + (workWidth - Width) * 0.5;
        Top = SystemParameters.WorkArea.Top + 16;
    }

    private void OnHudMouseLeftButtonDown(object sender, MouseButtonEventArgs e)
    {
        if (e.ChangedButton == MouseButton.Left)
        {
            try
            {
                DragMove();
            }
            catch
            {
                // Ignore drag race on button click.
            }
        }
    }

    private void OnStopClick(object sender, RoutedEventArgs e)
    {
        StopRequested?.Invoke();
    }
}
