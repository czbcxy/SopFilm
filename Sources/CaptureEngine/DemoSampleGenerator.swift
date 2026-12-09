import CoreGraphics
import CoreText
import Foundation
import FramingCore

/// Generates 4 high-fidelity `@2x` synthetic macOS desktop operation frames and matching
/// `SOPStepEvent`s so users can preview intelligent framing, minimap placement, frosted privacy
/// masking, and poster export in `< 0.2s` without needing recording permissions.
public enum DemoSampleGenerator {

    /// Logical frame size `1280×800pt`, rendered at `@2x` (`2560×1600px`).
    private static let frameSizePt = CGSize(width: 1280, height: 800)
    private static let scaleFactor: CGFloat = 2.0
    private static let frameSizePx = CGSize(width: 2560, height: 1600)
    private static let windowRectPt = CGRect(x: 90, y: 52, width: 1100, height: 696)

    public static func generateDemoSteps() -> [SOPStepEvent] {
        let baseTs = Int64(Date().timeIntervalSince1970 * 1000) - 8_000
        let winNorm = CoordinateNormalizer.normalizeLogicalRect(windowRectPt, frameSizePt: frameSizePt)

        // Step 1: Click「新建工作流」button on top-right toolbar (with sibling buttons & large window -> triggers minimap).
        let step1TargetPt = CGRect(x: 1036, y: 74, width: 124, height: 34)
        let step1SiblingsPt: [CGRect] = [
            CGRect(x: 924, y: 74, width: 96, height: 34),
            CGRect(x: 816, y: 74, width: 92, height: 34),
            CGRect(x: 346, y: 152, width: 240, height: 120),
            CGRect(x: 610, y: 152, width: 240, height: 120),
            CGRect(x: 874, y: 152, width: 286, height: 120)
        ]
        let step1Img = renderSyntheticDesktopFrame(scenario: .dashboardOverview)
        let step1 = SOPStepEvent(
            index: 1,
            timestampMs: baseTs,
            gesture: .click,
            modifiers: ["⌘", "N"],
            framePrePath: "demo://step-1",
            frameSizePx: frameSizePx,
            scaleFactor: scaleFactor,
            windowContext: WindowContext(
                appName: "CloudSail Studio",
                bundleId: "io.cloudsail.studio",
                windowTitle: "工作流总览 — 生产环境",
                windowBoundsNorm: winNorm
            ),
            pointerNorm: normPoint(CGPoint(x: step1TargetPt.midX + 10, y: step1TargetPt.midY + 2)),
            targetRectNorm: NormalizedTargetRect(rect: normRect(step1TargetPt), source: .ax),
            siblingRectsNorm: step1SiblingsPt.map(normRect),
            semantics: ElementSemantics(role: "AXButton", rawLabel: "新建工作流"),
            sensitiveRectsNorm: [],
            framePreImage: step1Img
        )

        // Step 2: Click「验证连接」inside API Key settings card surrounded by sensitive credentials
        // (API key, email, phone, internal IP:Port) — demonstrates automatic frosted-glass privacy masking!
        let step2TargetPt = CGRect(x: 660, y: 392, width: 118, height: 36)
        let step2SiblingsPt: [CGRect] = [
            CGRect(x: 794, y: 392, width: 110, height: 36),
            CGRect(x: 356, y: 212, width: 410, height: 34),
            CGRect(x: 356, y: 274, width: 410, height: 34),
            CGRect(x: 356, y: 336, width: 410, height: 34)
        ]
        let step2Sensitives: [SensitiveRegion] = [
            SensitiveRegion(
                rect: normRect(CGRect(x: 472, y: 217, width: 278, height: 24)),
                kind: .apiKey,
                matchedPreview: "sk-•••PqR",
                enabled: true
            ),
            SensitiveRegion(
                rect: normRect(CGRect(x: 472, y: 279, width: 220, height: 24)),
                kind: .email,
                matchedPreview: "ops•••.io",
                enabled: true
            ),
            SensitiveRegion(
                rect: normRect(CGRect(x: 472, y: 341, width: 162, height: 24)),
                kind: .internalIP,
                matchedPreview: "192•••80",
                enabled: true
            ),
            SensitiveRegion(
                rect: normRect(CGRect(x: 792, y: 279, width: 136, height: 24)),
                kind: .phone,
                matchedPreview: "138•••78",
                enabled: true
            )
        ]
        let step2Img = renderSyntheticDesktopFrame(scenario: .apiCredentials)
        let step2 = SOPStepEvent(
            index: 2,
            timestampMs: baseTs + 2_200,
            gesture: .click,
            modifiers: [],
            framePrePath: "demo://step-2",
            frameSizePx: frameSizePx,
            scaleFactor: scaleFactor,
            windowContext: WindowContext(
                appName: "CloudSail Studio",
                bundleId: "io.cloudsail.studio",
                windowTitle: "密钥与环境变量 — 生产环境",
                windowBoundsNorm: winNorm
            ),
            pointerNorm: normPoint(CGPoint(x: step2TargetPt.midX + 6, y: step2TargetPt.midY + 3)),
            targetRectNorm: NormalizedTargetRect(rect: normRect(step2TargetPt), source: .ax),
            siblingRectsNorm: step2SiblingsPt.map(normRect),
            semantics: ElementSemantics(role: "AXButton", rawLabel: "验证连接"),
            sensitiveRectsNorm: step2Sensitives,
            framePreImage: step2Img
        )

        // Step 3: Double-click「导出为高清长图」in export menu row with shortcut capsule.
        let step3TargetPt = CGRect(x: 410, y: 454, width: 268, height: 38)
        let step3SiblingsPt: [CGRect] = [
            CGRect(x: 410, y: 410, width: 268, height: 38),
            CGRect(x: 410, y: 498, width: 268, height: 38),
            CGRect(x: 410, y: 542, width: 268, height: 38)
        ]
        let step3Img = renderSyntheticDesktopFrame(scenario: .exportMenu)
        let step3 = SOPStepEvent(
            index: 3,
            timestampMs: baseTs + 4_600,
            gesture: .doubleClick,
            modifiers: ["⌘", "⇧", "E"],
            framePrePath: "demo://step-3",
            frameSizePx: frameSizePx,
            scaleFactor: scaleFactor,
            windowContext: WindowContext(
                appName: "CloudSail Studio",
                bundleId: "io.cloudsail.studio",
                windowTitle: "导出配置 — 生产环境",
                windowBoundsNorm: winNorm
            ),
            pointerNorm: normPoint(CGPoint(x: step3TargetPt.minX + 112, y: step3TargetPt.midY + 1)),
            targetRectNorm: NormalizedTargetRect(rect: normRect(step3TargetPt), source: .ax),
            siblingRectsNorm: step3SiblingsPt.map(normRect),
            semantics: ElementSemantics(role: "AXMenuItem", rawLabel: "导出为高清长图"),
            sensitiveRectsNorm: [],
            framePreImage: step3Img
        )

        // Step 4: Click「发布并分享」primary CTA hugging bottom-right of window (tests edge clamping).
        let step4TargetPt = CGRect(x: 1030, y: 690, width: 136, height: 38)
        let step4SiblingsPt: [CGRect] = [
            CGRect(x: 912, y: 690, width: 104, height: 38),
            CGRect(x: 348, y: 690, width: 160, height: 38)
        ]
        let step4Img = renderSyntheticDesktopFrame(scenario: .publishConfirm)
        let step4 = SOPStepEvent(
            index: 4,
            timestampMs: baseTs + 6_900,
            gesture: .click,
            modifiers: ["⌘", "⏎"],
            framePrePath: "demo://step-4",
            frameSizePx: frameSizePx,
            scaleFactor: scaleFactor,
            windowContext: WindowContext(
                appName: "CloudSail Studio",
                bundleId: "io.cloudsail.studio",
                windowTitle: "发布确认 — 生产环境",
                windowBoundsNorm: winNorm
            ),
            pointerNorm: normPoint(CGPoint(x: step4TargetPt.midX + 12, y: step4TargetPt.midY + 2)),
            targetRectNorm: NormalizedTargetRect(rect: normRect(step4TargetPt), source: .ax),
            siblingRectsNorm: step4SiblingsPt.map(normRect),
            semantics: ElementSemantics(role: "AXButton", rawLabel: "发布并分享"),
            sensitiveRectsNorm: [],
            framePreImage: step4Img
        )

        return [step1, step2, step3, step4]
    }

    private static func normPoint(_ pt: CGPoint) -> CGPoint {
        CoordinateNormalizer.normalizePoint(pt, inDisplayFramePt: CGRect(origin: .zero, size: frameSizePt))
    }

    private static func normRect(_ rect: CGRect) -> CGRect {
        CoordinateNormalizer.normalizeLogicalRect(rect, frameSizePt: frameSizePt)
    }

    // MARK: - High-DPI Synthetic macOS Desktop Renderer

    private enum DemoScenario {
        case dashboardOverview
        case apiCredentials
        case exportMenu
        case publishConfirm
    }

    private static func renderSyntheticDesktopFrame(scenario: DemoScenario) -> CGImage {
        let widthPx = Int(frameSizePx.width)
        let heightPx = Int(frameSizePx.height)
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        guard let ctx = CGContext(
            data: nil,
            width: widthPx,
            height: heightPx,
            bitsPerComponent: 8,
            bytesPerRow: widthPx * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            fatalError("Failed to create synthetic demo CGContext")
        }

        // Top-left logical coordinate system scaled by 2x.
        ctx.translateBy(x: 0, y: CGFloat(heightPx))
        ctx.scaleBy(x: scaleFactor, y: -scaleFactor)

        // 1. macOS Wallpaper Gradient
        let wallpaperColors = [
            rgba(0.11, 0.14, 0.24, 1),
            rgba(0.16, 0.22, 0.34, 1),
            rgba(0.09, 0.13, 0.21, 1)
        ] as CFArray
        if let grad = CGGradient(colorsSpace: colorSpace, colors: wallpaperColors, locations: [0, 0.55, 1]) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: 0, y: 0),
                end: CGPoint(x: frameSizePt.width, y: frameSizePt.height),
                options: []
            )
        }

        // macOS Menu Bar
        ctx.setFillColor(rgba(0.08, 0.10, 0.16, 0.72))
        ctx.fill(CGRect(x: 0, y: 0, width: frameSizePt.width, height: 26))
        drawText("  CloudSail Studio   文件   编辑   视图   工作流   帮助", at: CGPoint(x: 16, y: 6), size: 12, weight: .medium, color: rgba(0.92, 0.94, 0.98, 0.9), in: ctx)
        drawText("周三 11:08", at: CGPoint(x: frameSizePt.width - 84, y: 6), size: 12, weight: .medium, color: rgba(0.92, 0.94, 0.98, 0.85), in: ctx)

        // 2. Application Window Shell
        let win = windowRectPt
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -16), blur: 36, color: rgba(0, 0, 0, 0.45))
        fillRoundedRect(win, radius: 14, color: rgba(0.97, 0.98, 0.99, 1.0), in: ctx)
        ctx.restoreGState()

        // Clip inside window
        ctx.saveGState()
        let winPath = CGPath(roundedRect: win, cornerWidth: 14, cornerHeight: 14, transform: nil)
        ctx.addPath(winPath)
        ctx.clip()

        // Left Sidebar
        let sidebarRect = CGRect(x: win.minX, y: win.minY, width: 224, height: win.height)
        ctx.setFillColor(rgba(0.93, 0.95, 0.97, 1.0))
        ctx.fill(sidebarRect)
        ctx.setFillColor(rgba(0.84, 0.87, 0.91, 1.0))
        ctx.fill(CGRect(x: sidebarRect.maxX - 1, y: win.minY, width: 1, height: win.height))

        // Traffic lights
        let lightY = win.minY + 18
        fillCircle(center: CGPoint(x: win.minX + 22, y: lightY), radius: 6, color: rgba(0.98, 0.37, 0.34, 1), in: ctx)
        fillCircle(center: CGPoint(x: win.minX + 42, y: lightY), radius: 6, color: rgba(0.99, 0.74, 0.22, 1), in: ctx)
        fillCircle(center: CGPoint(x: win.minX + 62, y: lightY), radius: 6, color: rgba(0.18, 0.79, 0.33, 1), in: ctx)

        drawText("CloudSail Studio", at: CGPoint(x: win.minX + 20, y: win.minY + 46), size: 15, weight: .bold, color: rgba(0.11, 0.14, 0.21, 1), in: ctx)

        let navItems = [
            ("工作流总览", scenario == .dashboardOverview),
            ("密钥与环境变量", scenario == .apiCredentials),
            ("模板与导出", scenario == .exportMenu),
            ("发布与分享", scenario == .publishConfirm),
            ("审计日志", false),
            ("团队成员", false)
        ]
        for (idx, item) in navItems.enumerated() {
            let itemRect = CGRect(x: win.minX + 14, y: win.minY + 84 + CGFloat(idx) * 38, width: 196, height: 32)
            if item.1 {
                fillRoundedRect(itemRect, radius: 8, color: rgba(0.15, 0.39, 0.92, 0.12), in: ctx)
                drawText(item.0, at: CGPoint(x: itemRect.minX + 14, y: itemRect.minY + 8), size: 13, weight: .semibold, color: rgba(0.11, 0.32, 0.82, 1), in: ctx)
            } else {
                drawText(item.0, at: CGPoint(x: itemRect.minX + 14, y: itemRect.minY + 8), size: 13, weight: .regular, color: rgba(0.28, 0.33, 0.42, 1), in: ctx)
            }
        }

        // Top Toolbar inside main content pane
        let mainX = sidebarRect.maxX
        let toolbarRect = CGRect(x: mainX, y: win.minY, width: win.width - sidebarRect.width, height: 68)
        ctx.setFillColor(rgba(1, 1, 1, 1))
        ctx.fill(toolbarRect)
        ctx.setFillColor(rgba(0.88, 0.90, 0.93, 1))
        ctx.fill(CGRect(x: mainX, y: toolbarRect.maxY - 1, width: toolbarRect.width, height: 1))

        let pageTitle: String
        switch scenario {
        case .dashboardOverview: pageTitle = "工作流总览"
        case .apiCredentials: pageTitle = "密钥与环境变量"
        case .exportMenu: pageTitle = "模板与导出配置"
        case .publishConfirm: pageTitle = "发布与团队分享"
        }
        drawText(pageTitle, at: CGPoint(x: mainX + 28, y: win.minY + 23), size: 18, weight: .bold, color: rgba(0.09, 0.12, 0.19, 1), in: ctx)

        // Toolbar buttons (exact coords matching Step 1)
        drawButton(rect: CGRect(x: 816, y: 74, width: 92, height: 34), title: "筛选条件", style: .secondary, in: ctx)
        drawButton(rect: CGRect(x: 924, y: 74, width: 96, height: 34), title: "导入 JSON", style: .secondary, in: ctx)
        drawButton(rect: CGRect(x: 1036, y: 74, width: 124, height: 34), title: "+ 新建工作流", style: .primary, in: ctx)

        // Scenario-specific body content
        switch scenario {
        case .dashboardOverview:
            drawOverviewCards(in: ctx)
        case .apiCredentials:
            drawCredentialsForm(in: ctx)
        case .exportMenu:
            drawExportMenuView(in: ctx)
        case .publishConfirm:
            drawPublishConfirmView(in: ctx)
        }

        ctx.restoreGState()

        // Outer crisp window stroke
        ctx.setStrokeColor(rgba(0.75, 0.79, 0.86, 0.6))
        ctx.setLineWidth(1)
        ctx.addPath(winPath)
        ctx.strokePath()

        return ctx.makeImage()!
    }

    private static func drawOverviewCards(in ctx: CGContext) {
        let cards = [
            (CGRect(x: 346, y: 152, width: 240, height: 120), "今日运行次数", "1,428", "+18.4% 较昨日"),
            (CGRect(x: 610, y: 152, width: 240, height: 120), "自动化成功率", "99.92%", "平均耗时 340ms"),
            (CGRect(x: 874, y: 152, width: 286, height: 120), "已发布 SOP 胶片", "36 份", "最近更新 10 分钟前")
        ]
        for (rect, label, metric, sub) in cards {
            fillRoundedRect(rect, radius: 12, color: rgba(1, 1, 1, 1), in: ctx)
            strokeRoundedRect(rect, radius: 12, color: rgba(0.87, 0.90, 0.94, 1), width: 1, in: ctx)
            drawText(label, at: CGPoint(x: rect.minX + 18, y: rect.minY + 18), size: 12, weight: .medium, color: rgba(0.42, 0.47, 0.55, 1), in: ctx)
            drawText(metric, at: CGPoint(x: rect.minX + 18, y: rect.minY + 46), size: 26, weight: .bold, color: rgba(0.09, 0.12, 0.19, 1), in: ctx)
            drawText(sub, at: CGPoint(x: rect.minX + 18, y: rect.minY + 88), size: 11, weight: .medium, color: rgba(0.07, 0.54, 0.36, 1), in: ctx)
        }

        // Table below cards
        let tableRect = CGRect(x: 346, y: 300, width: 814, height: 370)
        fillRoundedRect(tableRect, radius: 12, color: rgba(1, 1, 1, 1), in: ctx)
        strokeRoundedRect(tableRect, radius: 12, color: rgba(0.87, 0.90, 0.94, 1), width: 1, in: ctx)
        drawText("最近编辑的工作流", at: CGPoint(x: tableRect.minX + 20, y: tableRect.minY + 18), size: 14, weight: .semibold, color: rgba(0.12, 0.16, 0.24, 1), in: ctx)

        let rows = [
            ("生产发版审批流 · v2.4", "运行中", "今天 10:42"),
            ("客户入驻自动建群", "运行中", "今天 09:15"),
            ("日报聚合同步飞书", "已暂停", "昨天 18:30"),
            ("数据库慢查询告警", "运行中", "昨天 14:12"),
            ("设计稿同步文档中心", "草稿", "3 天前")
        ]
        for (i, r) in rows.enumerated() {
            let y = tableRect.minY + 62 + CGFloat(i) * 56
            ctx.setFillColor(rgba(0.92, 0.94, 0.96, 1))
            ctx.fill(CGRect(x: tableRect.minX + 20, y: y - 10, width: tableRect.width - 40, height: 1))
            drawText(r.0, at: CGPoint(x: tableRect.minX + 24, y: y + 8), size: 13, weight: .medium, color: rgba(0.14, 0.18, 0.26, 1), in: ctx)
            drawText(r.1, at: CGPoint(x: tableRect.minX + 460, y: y + 8), size: 12, weight: .semibold, color: rgba(0.12, 0.45, 0.85, 1), in: ctx)
            drawText(r.2, at: CGPoint(x: tableRect.maxX - 130, y: y + 8), size: 12, weight: .regular, color: rgba(0.45, 0.50, 0.58, 1), in: ctx)
        }
    }

    private static func drawCredentialsForm(in ctx: CGContext) {
        let card = CGRect(x: 342, y: 152, width: 816, height: 312)
        fillRoundedRect(card, radius: 12, color: rgba(1, 1, 1, 1), in: ctx)
        strokeRoundedRect(card, radius: 12, color: rgba(0.86, 0.89, 0.94, 1), width: 1, in: ctx)

        drawText("外部服务凭据（自动本地脱敏演示）", at: CGPoint(x: card.minX + 22, y: card.minY + 20), size: 15, weight: .semibold, color: rgba(0.11, 0.14, 0.21, 1), in: ctx)

        let fields: [(String, CGRect, String, String?)] = [
            ("API Secret", CGRect(x: 356, y: 212, width: 410, height: 34), "sk-live-9482aBcDeFgHiJkLmNoPqR", nil),
            ("告警邮箱", CGRect(x: 356, y: 274, width: 410, height: 34), "ops-admin@cloudsail.io", "13812345678"),
            ("内网代理", CGRect(x: 356, y: 336, width: 410, height: 34), "192.168.10.42:8080", nil)
        ]

        for (label, rect, value, extraPhone) in fields {
            drawText(label, at: CGPoint(x: rect.minX + 6, y: rect.minY + 9), size: 13, weight: .medium, color: rgba(0.27, 0.32, 0.40, 1), in: ctx)
            let inputBox = CGRect(x: 462, y: rect.minY, width: 304, height: rect.height)
            fillRoundedRect(inputBox, radius: 7, color: rgba(0.96, 0.97, 0.99, 1), in: ctx)
            strokeRoundedRect(inputBox, radius: 7, color: rgba(0.82, 0.85, 0.91, 1), width: 1, in: ctx)
            drawText(value, at: CGPoint(x: inputBox.minX + 12, y: inputBox.minY + 9), size: 12, weight: .regular, color: rgba(0.16, 0.20, 0.28, 1), in: ctx, monospace: true)

            if let phone = extraPhone {
                let phoneBox = CGRect(x: 784, y: rect.minY, width: 160, height: rect.height)
                fillRoundedRect(phoneBox, radius: 7, color: rgba(0.96, 0.97, 0.99, 1), in: ctx)
                strokeRoundedRect(phoneBox, radius: 7, color: rgba(0.82, 0.85, 0.91, 1), width: 1, in: ctx)
                drawText(phone, at: CGPoint(x: phoneBox.minX + 12, y: phoneBox.minY + 9), size: 12, weight: .regular, color: rgba(0.16, 0.20, 0.28, 1), in: ctx, monospace: true)
            }
        }

        drawButton(rect: CGRect(x: 660, y: 392, width: 118, height: 36), title: "验证连接", style: .primary, in: ctx)
        drawButton(rect: CGRect(x: 794, y: 392, width: 110, height: 36), title: "重置密钥", style: .secondary, in: ctx)
    }

    private static func drawExportMenuView(in ctx: CGContext) {
        drawOverviewCards(in: ctx)

        // Elevated popup menu in center-left
        let menuRect = CGRect(x: 398, y: 398, width: 292, height: 196)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgba(0.05, 0.08, 0.16, 0.22))
        fillRoundedRect(menuRect, radius: 12, color: rgba(1, 1, 1, 0.98), in: ctx)
        ctx.restoreGState()
        strokeRoundedRect(menuRect, radius: 12, color: rgba(0.83, 0.86, 0.92, 1), width: 1, in: ctx)

        let items = [
            (CGRect(x: 410, y: 410, width: 268, height: 38), "复制单步特写图", "⌘C", false),
            (CGRect(x: 410, y: 454, width: 268, height: 38), "导出为高清长图", "⌘⇧E", true),
            (CGRect(x: 410, y: 498, width: 268, height: 38), "导出交互式 HTML", "⌘⇧H", false),
            (CGRect(x: 410, y: 542, width: 268, height: 38), "导出步骤 JSON", "⌘⇧J", false)
        ]
        for (rect, title, shortcut, highlighted) in items {
            if highlighted {
                fillRoundedRect(rect, radius: 8, color: rgba(0.14, 0.42, 0.94, 0.14), in: ctx)
            }
            drawText(title, at: CGPoint(x: rect.minX + 14, y: rect.minY + 11), size: 13, weight: highlighted ? .semibold : .regular, color: highlighted ? rgba(0.09, 0.32, 0.82, 1) : rgba(0.18, 0.22, 0.30, 1), in: ctx)
            drawText(shortcut, at: CGPoint(x: rect.maxX - 48, y: rect.minY + 11), size: 11, weight: .medium, color: rgba(0.45, 0.50, 0.58, 1), in: ctx, monospace: true)
        }
    }

    private static func drawPublishConfirmView(in ctx: CGContext) {
        let card = CGRect(x: 346, y: 154, width: 820, height: 506)
        fillRoundedRect(card, radius: 12, color: rgba(1, 1, 1, 1), in: ctx)
        strokeRoundedRect(card, radius: 12, color: rgba(0.86, 0.89, 0.94, 1), width: 1, in: ctx)

        drawText("准备发布 SOP 胶片指南", at: CGPoint(x: card.minX + 26, y: card.minY + 26), size: 17, weight: .bold, color: rgba(0.10, 0.14, 0.22, 1), in: ctx)
        drawText("包含 4 个智能局部特写分镜 · 自动脱敏 4 处敏感信息 · 支持飞书/Notion 一键粘贴", at: CGPoint(x: card.minX + 26, y: card.minY + 56), size: 13, weight: .regular, color: rgba(0.40, 0.45, 0.54, 1), in: ctx)

        let checklist = [
            "✓ 画面智能居中且保持清晰度（≤ 1.6x 放大上限）",
            "✓ 已自动隐藏系统鼠标并绘制高对比矢量指针",
            "✓ 全部凭据与个人隐私仅在本地完成毛玻璃脱敏",
            "✓ 生成单文件交互式 HTML 与 @2x 胶片长图"
        ]
        for (idx, line) in checklist.enumerated() {
            let y = card.minY + 112 + CGFloat(idx) * 44
            fillRoundedRect(CGRect(x: card.minX + 26, y: y, width: card.width - 52, height: 34), radius: 8, color: rgba(0.95, 0.98, 0.96, 1), in: ctx)
            drawText(line, at: CGPoint(x: card.minX + 40, y: y + 9), size: 13, weight: .medium, color: rgba(0.08, 0.44, 0.28, 1), in: ctx)
        }

        // Bottom footer action bar near window bottom-right
        drawButton(rect: CGRect(x: 348, y: 690, width: 160, height: 38), title: "存为本地草稿", style: .secondary, in: ctx)
        drawButton(rect: CGRect(x: 912, y: 690, width: 104, height: 38), title: "返回上一步", style: .secondary, in: ctx)
        drawButton(rect: CGRect(x: 1030, y: 690, width: 136, height: 38), title: "发布并分享", style: .primary, in: ctx)
    }

    // MARK: - Drawing Primitives

    private enum ButtonStyle {
        case primary
        case secondary
    }

    private enum TextWeight {
        case regular, medium, semibold, bold
    }

    private static func drawButton(rect: CGRect, title: String, style: ButtonStyle, in ctx: CGContext) {
        switch style {
        case .primary:
            fillRoundedRect(rect, radius: 8, color: rgba(0.14, 0.41, 0.94, 1), in: ctx)
            drawCenteredText(title, in: rect, size: 13, weight: .semibold, color: rgba(1, 1, 1, 1), in: ctx)
        case .secondary:
            fillRoundedRect(rect, radius: 8, color: rgba(0.96, 0.97, 0.99, 1), in: ctx)
            strokeRoundedRect(rect, radius: 8, color: rgba(0.82, 0.85, 0.90, 1), width: 1, in: ctx)
            drawCenteredText(title, in: rect, size: 13, weight: .medium, color: rgba(0.18, 0.22, 0.30, 1), in: ctx)
        }
    }

    private static func fillRoundedRect(_ rect: CGRect, radius: CGFloat, color: CGColor, in ctx: CGContext) {
        ctx.setFillColor(color)
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.addPath(path)
        ctx.fillPath()
    }

    private static func strokeRoundedRect(_ rect: CGRect, radius: CGFloat, color: CGColor, width: CGFloat, in ctx: CGContext) {
        ctx.setStrokeColor(color)
        ctx.setLineWidth(width)
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.addPath(path)
        ctx.strokePath()
    }

    private static func fillCircle(center: CGPoint, radius: CGFloat, color: CGColor, in ctx: CGContext) {
        ctx.setFillColor(color)
        ctx.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    private static func makeFont(size: CGFloat, weight: TextWeight, monospace: Bool) -> CTFont {
        if monospace {
            return CTFontCreateWithName("Menlo-Regular" as CFString, size, nil)
        }
        let name: String
        switch weight {
        case .regular: name = "PingFangSC-Regular"
        case .medium: name = "PingFangSC-Medium"
        case .semibold: name = "PingFangSC-Semibold"
        case .bold: name = "PingFangSC-Semibold"
        }
        return CTFontCreateWithName(name as CFString, size, nil)
    }

    private static func drawText(
        _ string: String,
        at originTopLeft: CGPoint,
        size: CGFloat,
        weight: TextWeight,
        color: CGColor,
        in ctx: CGContext,
        monospace: Bool = false
    ) {
        let font = makeFont(size: size, weight: weight, monospace: monospace)
        let attrs: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: color
        ]
        let attrStr = CFAttributedStringCreate(nil, string as CFString, attrs as CFDictionary)!
        let line = CTLineCreateWithAttributedString(attrStr)
        let ascent = CTFontGetAscent(font)

        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.translateBy(x: originTopLeft.x, y: originTopLeft.y + ascent)
        ctx.scaleBy(x: 1, y: -1)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    private static func drawCenteredText(
        _ string: String,
        in rect: CGRect,
        size: CGFloat,
        weight: TextWeight,
        color: CGColor,
        in ctx: CGContext
    ) {
        let font = makeFont(size: size, weight: weight, monospace: false)
        let attrs: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: color
        ]
        let attrStr = CFAttributedStringCreate(nil, string as CFString, attrs as CFDictionary)!
        let line = CTLineCreateWithAttributedString(attrStr)
        let bounds = CTLineGetBoundsWithOptions(line, [])
        let ascent = CTFontGetAscent(font)
        let descent = CTFontGetDescent(font)
        let textH = ascent + descent
        let drawX = rect.midX - bounds.width * 0.5
        let drawY = rect.midY - textH * 0.5

        drawText(string, at: CGPoint(x: drawX, y: drawY), size: size, weight: weight, color: color, in: ctx)
    }

    private static func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) -> CGColor {
        CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [r, g, b, a])!
    }
}
