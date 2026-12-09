using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Globalization;
using System.IO;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Microsoft.Win32;
using Gdi = System.Drawing;
using SopFilm.App.Capture;
using SopFilm.App.Rendering;
using SopFilm.Core;

namespace SopFilm.App.UI;

public partial class MainWindow : Window
{
    private readonly List<CapturedStepItem> _steps = new();
    private readonly WindowsCaptureSession _captureSession = new();
    private readonly GlobalHotkeyService _hotkeyService = new();
    private RecordingHudWindow? _hudWindow;

    private FilmThemeId _theme = FilmThemeId.DarkroomSilver;
    private FilmAspectRatio _aspectRatio = FilmAspectRatio.Ratio16x10;
    private bool _showLongStrip = true;
    private int _selectedIndex = -1;
    private bool _suppressSelectionEvents;
    private int _renderVersion;

    public MainWindow()
    {
        InitializeComponent();
        _captureSession.StepCaptured += OnStepCapturedFromBackground;
        _hotkeyService.HotkeyPressed += OnGlobalHotkeyPressed;

        Loaded += OnWindowLoaded;
        Closing += OnWindowClosing;
    }

    private void OnWindowLoaded(object sender, RoutedEventArgs e)
    {
        bool hotkeyOk = _hotkeyService.Register(this);
        if (!hotkeyOk)
        {
            StatusFooterText.Text = "提示: 全局热键 Alt+Shift+R 已被其他程序占用，可使用窗口按钮启停录制";
        }

        LoadDemoSteps();
    }

    private void OnWindowClosing(object? sender, CancelEventArgs e)
    {
        StopRecordingInternal(restoreWindow: false);
        _hotkeyService.Dispose();
        _captureSession.Dispose();
        DisposeAllSteps();
    }

    private void OnGlobalHotkeyPressed()
    {
        Dispatcher.Invoke(() =>
        {
            if (_captureSession.IsRecording)
            {
                StopRecordingInternal(restoreWindow: true);
            }
            else
            {
                StartRecordingInternal();
            }
        });
    }

    private void OnRecordToggleClick(object sender, RoutedEventArgs e)
    {
        if (_captureSession.IsRecording)
        {
            StopRecordingInternal(restoreWindow: true);
        }
        else
        {
            StartRecordingInternal();
        }
    }

    private void StartRecordingInternal()
    {
        if (_captureSession.IsRecording)
        {
            return;
        }

        // Start fresh when previous steps were only demo samples.
        if (_steps.Count > 0 && _steps[0].Step.FramePrePath.StartsWith("demo://", StringComparison.Ordinal))
        {
            DisposeAllSteps();
            RefreshStepListUi();
        }

        // Hide workbench automatically so it never occludes the target desktop app.
        Hide();

        _hudWindow = new RecordingHudWindow();
        _hudWindow.StopRequested += () => Dispatcher.Invoke(() => StopRecordingInternal(restoreWindow: true));
        _hudWindow.UpdateStepCount(_steps.Count);
        _hudWindow.Show();

        bool started = _captureSession.Start(_steps.Count);
        if (!started)
        {
            _hudWindow.Close();
            _hudWindow = null;
            Show();
            Activate();
            StatusFooterText.Text = "启动全局鼠标钩子失败，请以普通桌面会话运行。";
            return;
        }

        RecordToggleBtn.Content = "■ 停止录制 (Alt+Shift+R)";
        StatusFooterText.Text = "正在后台录制桌面操作…";
    }

    private void StopRecordingInternal(bool restoreWindow)
    {
        if (_captureSession.IsRecording)
        {
            _captureSession.Stop();
        }

        if (_hudWindow is not null)
        {
            try
            {
                _hudWindow.Close();
            }
            catch
            {
                // Ignore already-closed HUD.
            }

            _hudWindow = null;
        }

        RecordToggleBtn.Content = "● 开始录制 (Alt+Shift+R)";

        if (restoreWindow)
        {
            // Restore workbench and default to finished Long Strip preview!
            _showLongStrip = true;
            UpdatePreviewModeButtons();

            if (!IsVisible)
            {
                Show();
            }

            if (WindowState == WindowState.Minimized)
            {
                WindowState = WindowState.Normal;
            }

            Activate();
            Topmost = true;
            Topmost = false;

            RefreshStepListUi();
            TriggerPreviewRender();
            StatusFooterText.Text = _steps.Count > 0
                ? $"录制完成 · 共捕获 {_steps.Count} 步，已自动生成成品长图"
                : "录制已停止 · 未捕获到桌面点击步骤";
        }
    }

    private void OnStepCapturedFromBackground(CapturedStepItem item)
    {
        Dispatcher.BeginInvoke(() =>
        {
            item.Step.Index = _steps.Count + 1;
            _steps.Add(item);
            _selectedIndex = _steps.Count - 1;
            _hudWindow?.UpdateStepCount(_steps.Count);
            if (IsVisible)
            {
                RefreshStepListUi();
                TriggerPreviewRender();
            }
        });
    }

    private void OnLoadDemoClick(object sender, RoutedEventArgs e)
    {
        LoadDemoSteps();
    }

    private void LoadDemoSteps()
    {
        DisposeAllSteps();
        List<CapturedStepItem> demo = WindowsDemoSampleGenerator.GenerateDemoSteps();
        _steps.AddRange(demo);
        _selectedIndex = _steps.Count > 0 ? 0 : -1;
        DocumentTitleBox.Text = "CloudSail Studio 操作指南";
        _showLongStrip = true;
        UpdatePreviewModeButtons();
        RefreshStepListUi();
        TriggerPreviewRender();
        StatusFooterText.Text = "已加载 4 步高保真示例胶片 · 可切换主题或一键导出长图 / 交互 HTML";
    }

    private void OnClearStepsClick(object sender, RoutedEventArgs e)
    {
        DisposeAllSteps();
        _selectedIndex = -1;
        RefreshStepListUi();
        TriggerPreviewRender();
        StatusFooterText.Text = "已清空全部步骤";
    }

    private void OnLongStripModeClick(object sender, RoutedEventArgs e)
    {
        _showLongStrip = true;
        UpdatePreviewModeButtons();
        TriggerPreviewRender();
    }

    private void OnSingleFrameModeClick(object sender, RoutedEventArgs e)
    {
        _showLongStrip = false;
        if (_selectedIndex < 0 && _steps.Count > 0)
        {
            _selectedIndex = 0;
        }

        UpdatePreviewModeButtons();
        TriggerPreviewRender();
    }

    private void UpdatePreviewModeButtons()
    {
        LongStripModeBtn.Style = (Style)Resources[_showLongStrip ? "PrimaryButton" : "ToolbarButton"];
        SingleFrameModeBtn.Style = (Style)Resources[_showLongStrip ? "ToolbarButton" : "PrimaryButton"];
    }

    private void OnThemeSelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (!IsLoaded || ThemeCombo is null)
        {
            return;
        }

        if (ThemeCombo.SelectedItem is ComboBoxItem item && item.Tag is string tag && Enum.TryParse(tag, out FilmThemeId parsed))
        {
            _theme = parsed;
            TriggerPreviewRender();
        }
    }

    private void OnAspectSelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (!IsLoaded || AspectCombo is null)
        {
            return;
        }

        if (AspectCombo.SelectedItem is ComboBoxItem item && item.Tag is string tag && Enum.TryParse(tag, out FilmAspectRatio parsed))
        {
            _aspectRatio = parsed;
            TriggerPreviewRender();
        }
    }

    private void OnDocumentTitleChanged(object sender, RoutedEventArgs e)
    {
        if (IsLoaded && _showLongStrip)
        {
            TriggerPreviewRender();
        }
    }

    private void OnStepSelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_suppressSelectionEvents)
        {
            return;
        }

        _selectedIndex = StepsListBox.SelectedIndex;
        RefreshInspectorUi();
        if (!_showLongStrip)
        {
            TriggerPreviewRender();
        }
    }

    private void OnStepTitleEdited(object sender, RoutedEventArgs e) => ApplyEditedStepTitle();

    private void OnStepTitleApplyClick(object sender, RoutedEventArgs e) => ApplyEditedStepTitle();

    private void ApplyEditedStepTitle()
    {
        if (_selectedIndex < 0 || _selectedIndex >= _steps.Count)
        {
            return;
        }

        _steps[_selectedIndex].Step.CustomTitle = StepTitleEditBox.Text.Trim();
        RefreshStepListUi();
        TriggerPreviewRender();
    }

    private void OnDeleteStepClick(object sender, RoutedEventArgs e)
    {
        if (_selectedIndex < 0 || _selectedIndex >= _steps.Count)
        {
            return;
        }

        CapturedStepItem removed = _steps[_selectedIndex];
        _steps.RemoveAt(_selectedIndex);
        removed.Dispose();

        for (int i = 0; i < _steps.Count; i++)
        {
            _steps[i].Step.Index = i + 1;
        }

        _selectedIndex = Math.Min(_selectedIndex, _steps.Count - 1);
        RefreshStepListUi();
        TriggerPreviewRender();
    }

    private void OnCopyClipboardClick(object sender, RoutedEventArgs e)
    {
        if (_steps.Count == 0)
        {
            StatusFooterText.Text = "暂无可复制的步骤画面";
            return;
        }

        try
        {
            FilmRenderOptions opts = CurrentRenderOptions();
            using Gdi.Bitmap? bmp = _showLongStrip
                ? GdiLongStripExporter.RenderLongStrip(_steps, DocumentTitleBox.Text, opts)
                : RenderSelectedSingleCard(opts);

            if (bmp is not null)
            {
                GdiLongStripExporter.CopyBitmapToClipboard(bmp);
                StatusFooterText.Text = _showLongStrip
                    ? $"已复制 @2x 成品长图到剪贴板 ({bmp.Width}×{bmp.Height}px)，可直接粘贴到飞书 / 微信 / Notion"
                    : $"已复制当前单步特写图到剪贴板 ({bmp.Width}×{bmp.Height}px)";
            }
        }
        catch (Exception ex)
        {
            StatusFooterText.Text = $"复制剪贴板失败: {ex.Message}";
        }
    }

    private void OnExportPngClick(object sender, RoutedEventArgs e)
    {
        if (_steps.Count == 0)
        {
            StatusFooterText.Text = "暂无可导出的步骤画面";
            return;
        }

        SaveFileDialog dialog = new()
        {
            Title = "导出 @2x 高清 SOP 长图 PNG",
            Filter = "PNG 图片 (*.png)|*.png",
            FileName = $"SopFilm-{DateTime.Now:yyyyMMdd-HHmm}.png"
        };

        if (dialog.ShowDialog(this) != true)
        {
            return;
        }

        try
        {
            FilmRenderOptions opts = CurrentRenderOptions();
            using Gdi.Bitmap? bmp = GdiLongStripExporter.RenderLongStrip(_steps, DocumentTitleBox.Text, opts);
            if (bmp is not null)
            {
                byte[] bytes = GdiLongStripExporter.EncodePng(bmp);
                File.WriteAllBytes(dialog.FileName, bytes);
                StatusFooterText.Text = $"已导出 @2x PNG 长图: {dialog.FileName} ({bmp.Width}×{bmp.Height}px)";
            }
        }
        catch (Exception ex)
        {
            StatusFooterText.Text = $"导出 PNG 失败: {ex.Message}";
        }
    }

    private void OnExportHtmlClick(object sender, RoutedEventArgs e)
    {
        if (_steps.Count == 0)
        {
            StatusFooterText.Text = "暂无可导出的步骤数据";
            return;
        }

        SaveFileDialog dialog = new()
        {
            Title = "导出单文件离线交互式 HTML 胶片",
            Filter = "交互式 HTML (*.html)|*.html",
            FileName = $"SopFilm-{DateTime.Now:yyyyMMdd-HHmm}.html"
        };

        if (dialog.ShowDialog(this) != true)
        {
            return;
        }

        try
        {
            FilmRenderOptions opts = CurrentRenderOptions();
            string html = GdiLongStripExporter.ExportInteractiveHtml(_steps, DocumentTitleBox.Text, opts);
            File.WriteAllText(dialog.FileName, html, new UTF8Encoding(encoderShouldEmitUTF8Identifier: false));
            StatusFooterText.Text = $"已导出离线交互式 HTML: {dialog.FileName}";
        }
        catch (Exception ex)
        {
            StatusFooterText.Text = $"导出 HTML 失败: {ex.Message}";
        }
    }

    private FilmRenderOptions CurrentRenderOptions() =>
        new(Theme: _theme, AspectRatio: _aspectRatio, Scale: 2.0);

    private Gdi.Bitmap? RenderSelectedSingleCard(FilmRenderOptions opts)
    {
        int idx = Math.Clamp(_selectedIndex, 0, _steps.Count - 1);
        _steps[idx].Step.Index = idx + 1;
        return GdiFilmRenderer.RenderFrameCard(_steps[idx].Step, _steps[idx].FrameBitmap, _steps.Count, opts);
    }

    private void RefreshStepListUi()
    {
        _suppressSelectionEvents = true;
        try
        {
            StepsHeaderLabel.Text = $"胶片分镜 ({_steps.Count} 步)";
            StepsListBox.Items.Clear();

            for (int i = 0; i < _steps.Count; i++)
            {
                SopStepEvent s = _steps[i].Step;
                s.Index = i + 1;

                StackPanel row = new() { Orientation = Orientation.Vertical };
                StackPanel top = new() { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 3) };
                top.Children.Add(new TextBlock
                {
                    Text = string.Create(CultureInfo.InvariantCulture, $"{s.Index:D2}"),
                    Foreground = new SolidColorBrush(Color.FromRgb(245, 158, 11)),
                    FontFamily = new FontFamily("Consolas"),
                    FontWeight = FontWeights.Bold,
                    FontSize = 12,
                    Margin = new Thickness(0, 0, 8, 0)
                });
                top.Children.Add(new TextBlock
                {
                    Text = s.ResolvedTitle,
                    Foreground = new SolidColorBrush(Color.FromRgb(243, 244, 246)),
                    FontWeight = FontWeights.SemiBold,
                    FontSize = 12.5,
                    TextTrimming = TextTrimming.CharacterEllipsis
                });

                int maskCount = 0;
                foreach (SensitiveRegion r in s.SensitiveRectsNorm)
                {
                    if (r.Enabled)
                    {
                        maskCount++;
                    }
                }

                string meta = string.IsNullOrWhiteSpace(s.WindowContext.AppName) ? "Windows" : s.WindowContext.AppName;
                if (maskCount > 0)
                {
                    meta += $" · 已脱敏 {maskCount} 处";
                }

                row.Children.Add(top);
                row.Children.Add(new TextBlock
                {
                    Text = meta,
                    Foreground = new SolidColorBrush(Color.FromRgb(156, 163, 175)),
                    FontSize = 11
                });

                StepsListBox.Items.Add(row);
            }

            if (_selectedIndex >= 0 && _selectedIndex < _steps.Count)
            {
                StepsListBox.SelectedIndex = _selectedIndex;
            }
        }
        finally
        {
            _suppressSelectionEvents = false;
        }

        RefreshInspectorUi();
    }

    private void RefreshInspectorUi()
    {
        SensitiveToggleList.Children.Clear();

        if (_selectedIndex < 0 || _selectedIndex >= _steps.Count)
        {
            StepTitleEditBox.Text = string.Empty;
            StepTitleEditBox.IsEnabled = false;
            SensitiveSummaryLabel.Text = "敏感脱敏区域: 0 处";
            return;
        }

        SopStepEvent step = _steps[_selectedIndex].Step;
        StepTitleEditBox.IsEnabled = true;
        StepTitleEditBox.Text = step.ResolvedTitle;
        SensitiveSummaryLabel.Text = $"敏感脱敏区域: {step.SensitiveRectsNorm.Count} 处";

        foreach (SensitiveRegion region in step.SensitiveRectsNorm)
        {
            SensitiveRegion capturedRegion = region;
            CheckBox cb = new()
            {
                Content = $"{capturedRegion.Kind.DisplayName()} ({capturedRegion.MatchedPreview ?? "••••"})",
                IsChecked = capturedRegion.Enabled,
                Foreground = new SolidColorBrush(Color.FromRgb(229, 231, 235)),
                FontSize = 11.5,
                Margin = new Thickness(0, 2, 0, 2)
            };
            cb.Checked += (_, _) =>
            {
                capturedRegion.Enabled = true;
                RefreshStepListUi();
                TriggerPreviewRender();
            };
            cb.Unchecked += (_, _) =>
            {
                capturedRegion.Enabled = false;
                RefreshStepListUi();
                TriggerPreviewRender();
            };
            SensitiveToggleList.Children.Add(cb);
        }
    }

    private void TriggerPreviewRender()
    {
        if (_steps.Count == 0)
        {
            PreviewImage.Source = null;
            EmptyStateText.Visibility = Visibility.Visible;
            return;
        }

        EmptyStateText.Visibility = Visibility.Collapsed;

        int version = Interlocked.Increment(ref _renderVersion);
        FilmRenderOptions opts = CurrentRenderOptions();
        bool longStrip = _showLongStrip;
        int selected = Math.Clamp(_selectedIndex, 0, _steps.Count - 1);
        string title = DocumentTitleBox.Text;

        // Snapshot cloned bitmaps on UI thread to keep background GDI+ rendering 100% thread-safe.
        List<CapturedStepItem> snapshot = new(_steps.Count);
        for (int i = 0; i < _steps.Count; i++)
        {
            _steps[i].Step.Index = i + 1;
            snapshot.Add(new CapturedStepItem(_steps[i].Step, (Gdi.Bitmap)_steps[i].FrameBitmap.Clone()));
        }

        _ = Task.Run(() =>
        {
            try
            {
                using Gdi.Bitmap? rendered = longStrip
                    ? GdiLongStripExporter.RenderLongStrip(snapshot, title, opts)
                    : GdiFilmRenderer.RenderFrameCard(snapshot[selected].Step, snapshot[selected].FrameBitmap, snapshot.Count, opts);

                if (rendered is null)
                {
                    return;
                }

                BitmapImage wpfBitmap = GdiLongStripExporter.ToWpfBitmapImage(rendered);

                Dispatcher.BeginInvoke(() =>
                {
                    if (version == _renderVersion)
                    {
                        PreviewImage.Source = wpfBitmap;
                    }
                });
            }
            finally
            {
                foreach (CapturedStepItem s in snapshot)
                {
                    s.Dispose();
                }
            }
        });
    }

    private void DisposeAllSteps()
    {
        foreach (CapturedStepItem item in _steps)
        {
            item.Dispose();
        }

        _steps.Clear();
    }
}
