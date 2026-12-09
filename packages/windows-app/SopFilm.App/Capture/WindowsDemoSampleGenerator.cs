using System;
using System.Collections.Generic;
using Gdi = System.Drawing;
using Gdi2D = System.Drawing.Drawing2D;
using GdiImaging = System.Drawing.Imaging;
using GdiText = System.Drawing.Text;
using SopFilm.Core;

namespace SopFilm.App.Capture;

/// <summary>
/// Generates 4 high-fidelity @2x synthetic desktop operation frames (2560x1600px)
/// and matching SopStepEvents for instant preview, theme switching, privacy masking,
/// and poster export without requiring live recording first.
/// </summary>
internal static class WindowsDemoSampleGenerator
{
    private static readonly SizeD FrameSizePt = new(1280.0, 800.0);
    private const double ScaleFactor = 2.0;
    private static readonly SizeD FrameSizePx = new(2560.0, 1600.0);
    private static readonly RectD WindowRectPt = new(90.0, 52.0, 1100.0, 696.0);

    private enum DemoScenario
    {
        DashboardOverview,
        ApiCredentials,
        ExportMenu,
        PublishConfirm
    }

    public static List<CapturedStepItem> GenerateDemoSteps()
    {
        long baseTs = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() - 8_000;
        RectD winNorm = CoordinateNormalizer.NormalizeLogicalRect(WindowRectPt, FrameSizePt);

        // Step 1: Click「新建工作流」button on top-right toolbar.
        RectD step1Target = new(1036, 74, 124, 34);
        List<RectD> step1Siblings = new()
        {
            new(924, 74, 96, 34),
            new(816, 74, 92, 34),
            new(346, 152, 240, 120),
            new(610, 152, 240, 120),
            new(874, 152, 286, 120)
        };
        SopStepEvent step1 = new()
        {
            Index = 1,
            TimestampMs = baseTs,
            Gesture = StepGesture.Click,
            Modifiers = new List<string> { "Ctrl", "N" },
            FramePrePath = "demo://step-1",
            FrameSizePx = FrameSizePx,
            ScaleFactor = ScaleFactor,
            WindowContext = new WindowContext("CloudSail Studio", "CloudSail.exe", "工作流总览 — 生产环境", winNorm),
            PointerNorm = NormPoint(new PointD(step1Target.MidX + 10, step1Target.MidY + 2)),
            TargetRectNorm = new NormalizedTargetRect(NormRect(step1Target), TargetRectSource.Uia),
            SiblingRectsNorm = step1Siblings.ConvertAll(NormRect),
            Semantics = new ElementSemantics("Button", "新建工作流"),
            SensitiveRectsNorm = new List<SensitiveRegion>()
        };

        // Step 2: Click「验证连接」inside API credentials card with 4 auto-detected sensitive masks.
        RectD step2Target = new(660, 392, 118, 36);
        List<RectD> step2Siblings = new()
        {
            new(794, 392, 110, 36),
            new(356, 212, 410, 34),
            new(356, 274, 410, 34),
            new(356, 336, 410, 34)
        };
        List<SensitiveRegion> step2Sensitives = new()
        {
            new(NormRect(new RectD(472, 217, 278, 24)), SensitiveKind.ApiKey, "sk-•••PqR", enabled: true),
            new(NormRect(new RectD(472, 279, 220, 24)), SensitiveKind.Email, "ops•••.io", enabled: true),
            new(NormRect(new RectD(472, 341, 162, 24)), SensitiveKind.InternalIp, "192•••80", enabled: true),
            new(NormRect(new RectD(792, 279, 136, 24)), SensitiveKind.Phone, "138•••78", enabled: true)
        };
        SopStepEvent step2 = new()
        {
            Index = 2,
            TimestampMs = baseTs + 2_200,
            Gesture = StepGesture.Click,
            Modifiers = new List<string>(),
            FramePrePath = "demo://step-2",
            FrameSizePx = FrameSizePx,
            ScaleFactor = ScaleFactor,
            WindowContext = new WindowContext("CloudSail Studio", "CloudSail.exe", "密钥与环境变量 — 生产环境", winNorm),
            PointerNorm = NormPoint(new PointD(step2Target.MidX + 6, step2Target.MidY + 3)),
            TargetRectNorm = new NormalizedTargetRect(NormRect(step2Target), TargetRectSource.Uia),
            SiblingRectsNorm = step2Siblings.ConvertAll(NormRect),
            Semantics = new ElementSemantics("Button", "验证连接"),
            SensitiveRectsNorm = step2Sensitives
        };

        // Step 3: Double-click「导出为高清长图」in export popup menu.
        RectD step3Target = new(410, 454, 268, 38);
        List<RectD> step3Siblings = new()
        {
            new(410, 410, 268, 38),
            new(410, 498, 268, 38),
            new(410, 542, 268, 38)
        };
        SopStepEvent step3 = new()
        {
            Index = 3,
            TimestampMs = baseTs + 4_600,
            Gesture = StepGesture.DoubleClick,
            Modifiers = new List<string> { "Ctrl", "Shift", "E" },
            FramePrePath = "demo://step-3",
            FrameSizePx = FrameSizePx,
            ScaleFactor = ScaleFactor,
            WindowContext = new WindowContext("CloudSail Studio", "CloudSail.exe", "导出配置 — 生产环境", winNorm),
            PointerNorm = NormPoint(new PointD(step3Target.MinX + 112, step3Target.MidY + 1)),
            TargetRectNorm = new NormalizedTargetRect(NormRect(step3Target), TargetRectSource.Uia),
            SiblingRectsNorm = step3Siblings.ConvertAll(NormRect),
            Semantics = new ElementSemantics("MenuItem", "导出为高清长图"),
            SensitiveRectsNorm = new List<SensitiveRegion>()
        };

        // Step 4: Click「发布并分享」primary CTA hugging bottom-right of window.
        RectD step4Target = new(1030, 690, 136, 38);
        List<RectD> step4Siblings = new()
        {
            new(912, 690, 104, 38),
            new(348, 690, 160, 38)
        };
        SopStepEvent step4 = new()
        {
            Index = 4,
            TimestampMs = baseTs + 6_900,
            Gesture = StepGesture.Click,
            Modifiers = new List<string> { "Ctrl", "Enter" },
            FramePrePath = "demo://step-4",
            FrameSizePx = FrameSizePx,
            ScaleFactor = ScaleFactor,
            WindowContext = new WindowContext("CloudSail Studio", "CloudSail.exe", "发布确认 — 生产环境", winNorm),
            PointerNorm = NormPoint(new PointD(step4Target.MidX + 12, step4Target.MidY + 2)),
            TargetRectNorm = new NormalizedTargetRect(NormRect(step4Target), TargetRectSource.Uia),
            SiblingRectsNorm = step4Siblings.ConvertAll(NormRect),
            Semantics = new ElementSemantics("Button", "发布并分享"),
            SensitiveRectsNorm = new List<SensitiveRegion>()
        };

        return new List<CapturedStepItem>
        {
            new(step1, RenderSyntheticDesktopFrame(DemoScenario.DashboardOverview)),
            new(step2, RenderSyntheticDesktopFrame(DemoScenario.ApiCredentials)),
            new(step3, RenderSyntheticDesktopFrame(DemoScenario.ExportMenu)),
            new(step4, RenderSyntheticDesktopFrame(DemoScenario.PublishConfirm))
        };
    }

    private static PointD NormPoint(PointD pt) =>
        CoordinateNormalizer.NormalizePoint(pt, new RectD(0, 0, FrameSizePt.Width, FrameSizePt.Height));

    private static RectD NormRect(RectD rect) =>
        CoordinateNormalizer.NormalizeLogicalRect(rect, FrameSizePt);

    private static Gdi.Bitmap RenderSyntheticDesktopFrame(DemoScenario scenario)
    {
        Gdi.Bitmap bmp = new((int)FrameSizePx.Width, (int)FrameSizePx.Height, GdiImaging.PixelFormat.Format32bppArgb);
        using Gdi.Graphics g = Gdi.Graphics.FromImage(bmp);
        g.SmoothingMode = Gdi2D.SmoothingMode.AntiAlias;
        g.InterpolationMode = Gdi2D.InterpolationMode.HighQualityBicubic;
        g.PixelOffsetMode = Gdi2D.PixelOffsetMode.HighQuality;
        g.TextRenderingHint = GdiText.TextRenderingHint.AntiAliasGridFit;
        g.ScaleTransform((float)ScaleFactor, (float)ScaleFactor);

        // 1. Desktop Wallpaper Gradient
        using (Gdi2D.LinearGradientBrush wallBrush = new(
            new Gdi.RectangleF(0, 0, (float)FrameSizePt.Width, (float)FrameSizePt.Height),
            Gdi.Color.FromArgb(255, 24, 34, 62),
            Gdi.Color.FromArgb(255, 18, 28, 48),
            40f))
        {
            g.FillRectangle(wallBrush, 0, 0, (float)FrameSizePt.Width, (float)FrameSizePt.Height);
        }

        // Windows 11-style subtle bottom taskbar
        using (Gdi.SolidBrush taskBrush = new(Gdi.Color.FromArgb(190, 16, 20, 32)))
        {
            g.FillRectangle(taskBrush, 0, (float)FrameSizePt.Height - 36, (float)FrameSizePt.Width, 36);
        }

        DrawText(g, "CloudSail Studio · Windows 11", 20, (float)FrameSizePt.Height - 26, 11.5f, false, Gdi.Color.FromArgb(220, 226, 232, 240));
        DrawText(g, "11:08", (float)FrameSizePt.Width - 56, (float)FrameSizePt.Height - 26, 11.5f, false, Gdi.Color.FromArgb(220, 226, 232, 240));

        // 2. Application Window Shell
        Gdi.RectangleF win = new((float)WindowRectPt.X, (float)WindowRectPt.Y, (float)WindowRectPt.Width, (float)WindowRectPt.Height);
        using (Gdi2D.GraphicsPath shadowPath = RoundedRect(new Gdi.RectangleF(win.X - 6, win.Y + 10, win.Width + 12, win.Height + 12), 16f))
        using (Gdi.SolidBrush shadowBrush = new(Gdi.Color.FromArgb(95, 0, 0, 0)))
        {
            g.FillPath(shadowBrush, shadowPath);
        }

        using (Gdi2D.GraphicsPath winPath = RoundedRect(win, 12f))
        {
            using Gdi.SolidBrush winBg = new(Gdi.Color.FromArgb(255, 247, 250, 252));
            g.FillPath(winBg, winPath);

            Gdi2D.GraphicsState state = g.Save();
            g.SetClip(winPath);

            // Left Sidebar
            Gdi.RectangleF sidebar = new(win.X, win.Y, 224f, win.Height);
            using (Gdi.SolidBrush sideBg = new(Gdi.Color.FromArgb(255, 237, 242, 247)))
            {
                g.FillRectangle(sideBg, sidebar);
            }

            using (Gdi.SolidBrush divBrush = new(Gdi.Color.FromArgb(255, 214, 222, 232)))
            {
                g.FillRectangle(divBrush, sidebar.Right - 1, win.Y, 1, win.Height);
            }

            DrawText(g, "CloudSail Studio", win.X + 20, win.Y + 24, 15f, true, Gdi.Color.FromArgb(255, 28, 36, 54));

            (string Label, bool Active)[] navItems =
            {
                ("工作流总览", scenario == DemoScenario.DashboardOverview),
                ("密钥与环境变量", scenario == DemoScenario.ApiCredentials),
                ("模板与导出", scenario == DemoScenario.ExportMenu),
                ("发布与分享", scenario == DemoScenario.PublishConfirm),
                ("审计日志", false),
                ("团队成员", false)
            };

            for (int i = 0; i < navItems.Length; i++)
            {
                Gdi.RectangleF itemRect = new(win.X + 14, win.Y + 72 + i * 38, 196, 32);
                if (navItems[i].Active)
                {
                    FillRounded(g, itemRect, 8f, Gdi.Color.FromArgb(32, 37, 99, 235));
                    DrawText(g, navItems[i].Label, itemRect.X + 14, itemRect.Y + 7, 12.5f, true, Gdi.Color.FromArgb(255, 28, 82, 209));
                }
                else
                {
                    DrawText(g, navItems[i].Label, itemRect.X + 14, itemRect.Y + 7, 12.5f, false, Gdi.Color.FromArgb(255, 71, 85, 105));
                }
            }

            // Top Toolbar
            float mainX = sidebar.Right;
            Gdi.RectangleF toolbar = new(mainX, win.Y, win.Width - sidebar.Width, 68f);
            using (Gdi.SolidBrush tbBg = new(Gdi.Color.White))
            {
                g.FillRectangle(tbBg, toolbar);
            }

            using (Gdi.SolidBrush tbBorder = new(Gdi.Color.FromArgb(255, 224, 230, 238)))
            {
                g.FillRectangle(tbBorder, mainX, toolbar.Bottom - 1, toolbar.Width, 1);
            }

            string pageTitle = scenario switch
            {
                DemoScenario.DashboardOverview => "工作流总览",
                DemoScenario.ApiCredentials => "密钥与环境变量",
                DemoScenario.ExportMenu => "模板与导出配置",
                DemoScenario.PublishConfirm => "发布与团队分享",
                _ => "工作流总览"
            };
            DrawText(g, pageTitle, mainX + 28, win.Y + 21, 17.5f, true, Gdi.Color.FromArgb(255, 22, 30, 48));

            DrawButton(g, new Gdi.RectangleF(816, 74, 92, 34), "筛选条件", primary: false);
            DrawButton(g, new Gdi.RectangleF(924, 74, 96, 34), "导入 JSON", primary: false);
            DrawButton(g, new Gdi.RectangleF(1036, 74, 124, 34), "+ 新建工作流", primary: true);

            switch (scenario)
            {
                case DemoScenario.DashboardOverview:
                    DrawOverviewCards(g);
                    break;
                case DemoScenario.ApiCredentials:
                    DrawCredentialsForm(g);
                    break;
                case DemoScenario.ExportMenu:
                    DrawExportMenuView(g);
                    break;
                case DemoScenario.PublishConfirm:
                    DrawPublishConfirmView(g);
                    break;
            }

            g.Restore(state);

            using Gdi.Pen winBorder = new(Gdi.Color.FromArgb(160, 190, 200, 220), 1f);
            g.DrawPath(winBorder, winPath);
        }

        return bmp;
    }

    private static void DrawOverviewCards(Gdi.Graphics g)
    {
        (Gdi.RectangleF Rect, string Label, string Metric, string Sub)[] cards =
        {
            (new(346, 152, 240, 120), "今日运行次数", "1,428", "+18.4% 较昨日"),
            (new(610, 152, 240, 120), "自动化成功率", "99.92%", "平均耗时 340ms"),
            (new(874, 152, 286, 120), "已发布 SOP 胶片", "36 份", "最近更新 10 分钟前")
        };

        foreach (var c in cards)
        {
            FillRounded(g, c.Rect, 12f, Gdi.Color.White);
            StrokeRounded(g, c.Rect, 12f, Gdi.Color.FromArgb(255, 222, 230, 240), 1f);
            DrawText(g, c.Label, c.Rect.X + 18, c.Rect.Y + 18, 12f, false, Gdi.Color.FromArgb(255, 107, 119, 140));
            DrawText(g, c.Metric, c.Rect.X + 18, c.Rect.Y + 46, 24f, true, Gdi.Color.FromArgb(255, 22, 30, 48));
            DrawText(g, c.Sub, c.Rect.X + 18, c.Rect.Y + 86, 11f, false, Gdi.Color.FromArgb(255, 16, 138, 92));
        }

        Gdi.RectangleF table = new(346, 300, 814, 370);
        FillRounded(g, table, 12f, Gdi.Color.White);
        StrokeRounded(g, table, 12f, Gdi.Color.FromArgb(255, 222, 230, 240), 1f);
        DrawText(g, "最近编辑的工作流", table.X + 20, table.Y + 18, 14f, true, Gdi.Color.FromArgb(255, 30, 41, 61));

        (string Name, string Status, string Time)[] rows =
        {
            ("生产发版审批流 · v2.4", "运行中", "今天 10:42"),
            ("客户入驻自动建群", "运行中", "今天 09:15"),
            ("日报聚合同步飞书", "已暂停", "昨天 18:30"),
            ("数据库慢查询告警", "运行中", "昨天 14:12"),
            ("设计稿同步文档中心", "草稿", "3 天前")
        };

        using Gdi.SolidBrush lineBrush = new(Gdi.Color.FromArgb(255, 234, 240, 246));
        for (int i = 0; i < rows.Length; i++)
        {
            float y = table.Y + 62 + i * 56;
            g.FillRectangle(lineBrush, table.X + 20, y - 10, table.Width - 40, 1);
            DrawText(g, rows[i].Name, table.X + 24, y + 6, 12.5f, false, Gdi.Color.FromArgb(255, 36, 46, 66));
            DrawText(g, rows[i].Status, table.X + 460, y + 6, 12f, true, Gdi.Color.FromArgb(255, 30, 115, 217));
            DrawText(g, rows[i].Time, table.Right - 130, y + 6, 11.5f, false, Gdi.Color.FromArgb(255, 115, 128, 148));
        }
    }

    private static void DrawCredentialsForm(Gdi.Graphics g)
    {
        Gdi.RectangleF card = new(342, 152, 816, 312);
        FillRounded(g, card, 12f, Gdi.Color.White);
        StrokeRounded(g, card, 12f, Gdi.Color.FromArgb(255, 219, 227, 240), 1f);
        DrawText(g, "外部服务凭据（自动本地脱敏演示）", card.X + 22, card.Y + 20, 14.5f, true, Gdi.Color.FromArgb(255, 28, 36, 54));

        (string Label, float Y, string Value, string? Phone)[] fields =
        {
            ("API Secret", 212f, "sk-live-9482aBcDeFgHiJkLmNoPqR", null),
            ("告警邮箱", 274f, "ops-admin@cloudsail.io", "13812345678"),
            ("内网代理", 336f, "192.168.10.42:8080", null)
        };

        foreach (var f in fields)
        {
            DrawText(g, f.Label, 362f, f.Y + 8, 12.5f, false, Gdi.Color.FromArgb(255, 68, 82, 102));
            Gdi.RectangleF inputBox = new(462, f.Y, 304, 34);
            FillRounded(g, inputBox, 7f, Gdi.Color.FromArgb(255, 245, 248, 252));
            StrokeRounded(g, inputBox, 7f, Gdi.Color.FromArgb(255, 209, 217, 232), 1f);
            DrawText(g, f.Value, inputBox.X + 12, inputBox.Y + 9, 11.5f, false, Gdi.Color.FromArgb(255, 41, 51, 71), monospace: true);

            if (f.Phone is not null)
            {
                Gdi.RectangleF phoneBox = new(784, f.Y, 160, 34);
                FillRounded(g, phoneBox, 7f, Gdi.Color.FromArgb(255, 245, 248, 252));
                StrokeRounded(g, phoneBox, 7f, Gdi.Color.FromArgb(255, 209, 217, 232), 1f);
                DrawText(g, f.Phone, phoneBox.X + 12, phoneBox.Y + 9, 11.5f, false, Gdi.Color.FromArgb(255, 41, 51, 71), monospace: true);
            }
        }

        DrawButton(g, new Gdi.RectangleF(660, 392, 118, 36), "验证连接", primary: true);
        DrawButton(g, new Gdi.RectangleF(794, 392, 110, 36), "重置密钥", primary: false);
    }

    private static void DrawExportMenuView(Gdi.Graphics g)
    {
        DrawOverviewCards(g);

        Gdi.RectangleF menu = new(398, 398, 292, 196);
        FillRounded(g, new Gdi.RectangleF(menu.X + 2, menu.Y + 6, menu.Width, menu.Height), 12f, Gdi.Color.FromArgb(55, 12, 20, 40));
        FillRounded(g, menu, 12f, Gdi.Color.FromArgb(250, 255, 255, 255));
        StrokeRounded(g, menu, 12f, Gdi.Color.FromArgb(255, 212, 220, 235), 1f);

        (Gdi.RectangleF Rect, string Title, string Shortcut, bool Highlight)[] items =
        {
            (new(410, 410, 268, 38), "复制单步特写图", "Ctrl+C", false),
            (new(410, 454, 268, 38), "导出为高清长图", "Ctrl+Shift+E", true),
            (new(410, 498, 268, 38), "导出交互式 HTML", "Ctrl+Shift+H", false),
            (new(410, 542, 268, 38), "导出步骤 JSON", "Ctrl+Shift+J", false)
        };

        foreach (var item in items)
        {
            if (item.Highlight)
            {
                FillRounded(g, item.Rect, 8f, Gdi.Color.FromArgb(36, 36, 107, 240));
            }

            DrawText(g, item.Title, item.Rect.X + 14, item.Rect.Y + 10, 12.5f, item.Highlight,
                item.Highlight ? Gdi.Color.FromArgb(255, 23, 82, 209) : Gdi.Color.FromArgb(255, 46, 56, 76));
            DrawText(g, item.Shortcut, item.Rect.Right - 84, item.Rect.Y + 11, 10.5f, false,
                Gdi.Color.FromArgb(255, 115, 128, 148), monospace: true);
        }
    }

    private static void DrawPublishConfirmView(Gdi.Graphics g)
    {
        Gdi.RectangleF card = new(346, 154, 820, 506);
        FillRounded(g, card, 12f, Gdi.Color.White);
        StrokeRounded(g, card, 12f, Gdi.Color.FromArgb(255, 219, 227, 240), 1f);
        DrawText(g, "准备发布 SOP 胶片指南", card.X + 26, card.Y + 26, 16.5f, true, Gdi.Color.FromArgb(255, 26, 36, 56));
        DrawText(g, "包含 4 个智能局部特写分镜 · 自动脱敏 4 处敏感信息 · 支持飞书/Notion 一键粘贴", card.X + 26, card.Y + 56, 12.5f, false, Gdi.Color.FromArgb(255, 102, 115, 138));

        string[] checks =
        {
            "✓ 画面智能居中且保持清晰度（≤ 1.6x 放大上限）",
            "✓ 已自动隐藏系统鼠标并绘制高对比矢量指针",
            "✓ 全部凭据与个人隐私仅在本地完成毛玻璃脱敏",
            "✓ 生成单文件交互式 HTML 与 @2x 胶片长图"
        };

        for (int i = 0; i < checks.Length; i++)
        {
            float y = card.Y + 112 + i * 44;
            FillRounded(g, new Gdi.RectangleF(card.X + 26, y, card.Width - 52, 34), 8f, Gdi.Color.FromArgb(255, 242, 250, 245));
            DrawText(g, checks[i], card.X + 40, y + 8, 12.5f, false, Gdi.Color.FromArgb(255, 20, 112, 71));
        }

        DrawButton(g, new Gdi.RectangleF(348, 690, 160, 38), "存为本地草稿", primary: false);
        DrawButton(g, new Gdi.RectangleF(912, 690, 104, 38), "返回上一步", primary: false);
        DrawButton(g, new Gdi.RectangleF(1030, 690, 136, 38), "发布并分享", primary: true);
    }

    private static void DrawButton(Gdi.Graphics g, Gdi.RectangleF rect, string title, bool primary)
    {
        if (primary)
        {
            FillRounded(g, rect, 8f, Gdi.Color.FromArgb(255, 36, 105, 240));
            DrawCenteredText(g, title, rect, 12.5f, true, Gdi.Color.White);
        }
        else
        {
            FillRounded(g, rect, 8f, Gdi.Color.FromArgb(255, 245, 248, 252));
            StrokeRounded(g, rect, 8f, Gdi.Color.FromArgb(255, 209, 217, 230), 1f);
            DrawCenteredText(g, title, rect, 12.5f, false, Gdi.Color.FromArgb(255, 46, 56, 76));
        }
    }

    private static void FillRounded(Gdi.Graphics g, Gdi.RectangleF rect, float radius, Gdi.Color color)
    {
        using Gdi2D.GraphicsPath path = RoundedRect(rect, radius);
        using Gdi.SolidBrush brush = new(color);
        g.FillPath(brush, path);
    }

    private static void StrokeRounded(Gdi.Graphics g, Gdi.RectangleF rect, float radius, Gdi.Color color, float width)
    {
        using Gdi2D.GraphicsPath path = RoundedRect(rect, radius);
        using Gdi.Pen pen = new(color, width);
        g.DrawPath(pen, path);
    }

    private static Gdi2D.GraphicsPath RoundedRect(Gdi.RectangleF rect, float radius)
    {
        Gdi2D.GraphicsPath path = new();
        float d = Math.Min(radius * 2f, Math.Min(rect.Width, rect.Height));
        if (d <= 0.5f)
        {
            path.AddRectangle(rect);
            return path;
        }

        path.AddArc(rect.X, rect.Y, d, d, 180, 90);
        path.AddArc(rect.Right - d, rect.Y, d, d, 270, 90);
        path.AddArc(rect.Right - d, rect.Bottom - d, d, d, 0, 90);
        path.AddArc(rect.X, rect.Bottom - d, d, d, 90, 90);
        path.CloseFigure();
        return path;
    }

    private static void DrawText(Gdi.Graphics g, string text, float x, float y, float sizePx, bool bold, Gdi.Color color, bool monospace = false)
    {
        string family = monospace ? "Consolas" : "Microsoft YaHei UI";
        using Gdi.Font font = new(family, sizePx, bold ? Gdi.FontStyle.Bold : Gdi.FontStyle.Regular, Gdi.GraphicsUnit.Pixel);
        using Gdi.SolidBrush brush = new(color);
        g.DrawString(text, font, brush, x, y);
    }

    private static void DrawCenteredText(Gdi.Graphics g, string text, Gdi.RectangleF rect, float sizePx, bool bold, Gdi.Color color)
    {
        using Gdi.Font font = new("Microsoft YaHei UI", sizePx, bold ? Gdi.FontStyle.Bold : Gdi.FontStyle.Regular, Gdi.GraphicsUnit.Pixel);
        using Gdi.SolidBrush brush = new(color);
        using Gdi.StringFormat fmt = new()
        {
            Alignment = Gdi.StringAlignment.Center,
            LineAlignment = Gdi.StringAlignment.Center,
            Trimming = Gdi.StringTrimming.EllipsisCharacter,
            FormatFlags = Gdi.StringFormatFlags.NoWrap
        };
        g.DrawString(text, font, brush, rect, fmt);
    }
}
