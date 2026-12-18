import CoreGraphics
import Foundation

/// Handled pointer gestures captured during an SOP recording.
public enum StepGesture: String, Codable, Sendable, CaseIterable {
    case click
    case doubleClick
    case rightClick
    case drag
}

/// How the target UI element rectangle was acquired.
public enum TargetRectSource: String, Codable, Sendable, CaseIterable {
    case ax
    case dom
    case cvFallback
    case pointFallback

    public var displayBadge: String {
        switch self {
        case .ax: return "AX 控件树"
        case .dom: return "DOM 语义"
        case .cvFallback: return "边缘拟合"
        case .pointFallback: return "焦点框"
        }
    }
}

/// Target bounding box normalized to `[0, 1]` relative to `framePre` top-left.
public struct NormalizedTargetRect: Codable, Equatable, Sendable {
    public var rect: CGRect
    public var source: TargetRectSource

    public init(rect: CGRect, source: TargetRectSource) {
        self.rect = rect
        self.source = source
    }
}

/// Top-most active window context at capture time.
public struct WindowContext: Codable, Equatable, Sendable {
    public var appName: String
    public var bundleId: String
    public var windowTitle: String
    /// Window rectangle normalized to `[0, 1]` relative to `framePre` top-left.
    public var windowBoundsNorm: CGRect

    public init(
        appName: String,
        bundleId: String,
        windowTitle: String,
        windowBoundsNorm: CGRect
    ) {
        self.appName = appName
        self.bundleId = bundleId
        self.windowTitle = windowTitle
        self.windowBoundsNorm = windowBoundsNorm
    }
}

/// Semantic metadata extracted from Accessibility / DOM.
public struct ElementSemantics: Codable, Equatable, Sendable {
    public var role: String
    public var rawLabel: String
    public var isSecureField: Bool

    public init(role: String, rawLabel: String, isSecureField: Bool = false) {
        self.role = role
        self.rawLabel = rawLabel
        self.isSecureField = isSecureField
    }
}

/// Classification of sensitive regions detected locally on-device.
public enum SensitiveKind: String, Codable, Sendable, CaseIterable {
    case apiKey
    case token
    case email
    case phone
    case idCard
    case bankCard
    case internalIP
    case passwordField
    case custom

    public var displayName: String {
        switch self {
        case .apiKey: return "API 密钥"
        case .token: return "认证令牌"
        case .email: return "邮箱地址"
        case .phone: return "手机号"
        case .idCard: return "身份证号"
        case .bankCard: return "银行卡号"
        case .internalIP: return "内网地址"
        case .passwordField: return "密码输入框"
        case .custom: return "自定义脱敏"
        }
    }
}

/// A detected or user-added sensitive region normalized to `[0, 1]` of `framePre`.
public struct SensitiveRegion: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var rect: CGRect
    public var kind: SensitiveKind
    public var matchedPreview: String?
    public var enabled: Bool

    public init(
        id: UUID = UUID(),
        rect: CGRect,
        kind: SensitiveKind,
        matchedPreview: String? = nil,
        enabled: Bool = true
    ) {
        self.id = id
        self.rect = rect
        self.kind = kind
        self.matchedPreview = matchedPreview
        self.enabled = enabled
    }
}

/// View framing mode for a step card (`closeup` smart crop vs `full` window overview).
public enum StepViewMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case closeup
    case full

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .closeup: return "智能特写"
        case .full: return "完整大屏"
        }
    }
}

/// Unified SOP step data contract shared across CaptureEngine, FramingCore, FilmRenderer, and SopFilmApp.
/// All geometric coordinates are normalized to `[0, 1]` relative to the top-left of `framePre`.
public struct SOPStepEvent: Identifiable, Codable, Sendable {
    public var id: UUID { stepId }

    public var stepId: UUID
    public var index: Int
    public var timestampMs: Int64
    public var gesture: StepGesture
    public var modifiers: [String]

    public var framePrePath: String
    public var framePostPath: String?
    public var frameSizePx: CGSize
    public var scaleFactor: CGFloat

    public var windowContext: WindowContext
    public var pointerNorm: CGPoint
    public var dragEndNorm: CGPoint?
    public var targetRectNorm: NormalizedTargetRect
    public var siblingRectsNorm: [CGRect]
    public var semantics: ElementSemantics
    public var sensitiveRectsNorm: [SensitiveRegion]

    /// User-edited or AI-polished display title override.
    public var customTitle: String?
    /// Optional user-dragged framing focus override in `[0, 1]` `framePre` coordinates.
    public var customFocusNorm: CGPoint?
    /// Optional per-step framing view mode override (`nil` inherits global setting).
    public var viewModeOverride: StepViewMode?
    /// Optional per-step cursor & ripple visibility override (`nil` inherits global setting).
    public var showCursorOverride: Bool?
    /// Whether this step was flagged as a window-activation noise click.
    public var isActivationNoise: Bool

    /// In-memory CGImage references (excluded from Codable JSON representation).
    public var framePreImage: CGImage?
    public var framePostImage: CGImage?

    private enum CodingKeys: String, CodingKey {
        case stepId
        case index
        case timestampMs
        case gesture
        case modifiers
        case framePrePath
        case framePostPath
        case frameSizePx
        case scaleFactor
        case windowContext
        case pointerNorm
        case dragEndNorm
        case targetRectNorm
        case siblingRectsNorm
        case semantics
        case sensitiveRectsNorm
        case customTitle
        case customFocusNorm
        case viewModeOverride
        case showCursorOverride
        case isActivationNoise
    }

    public init(
        stepId: UUID = UUID(),
        index: Int,
        timestampMs: Int64,
        gesture: StepGesture,
        modifiers: [String] = [],
        framePrePath: String = "",
        framePostPath: String? = nil,
        frameSizePx: CGSize,
        scaleFactor: CGFloat = 2.0,
        windowContext: WindowContext,
        pointerNorm: CGPoint,
        dragEndNorm: CGPoint? = nil,
        targetRectNorm: NormalizedTargetRect,
        siblingRectsNorm: [CGRect] = [],
        semantics: ElementSemantics,
        sensitiveRectsNorm: [SensitiveRegion] = [],
        customTitle: String? = nil,
        customFocusNorm: CGPoint? = nil,
        viewModeOverride: StepViewMode? = nil,
        showCursorOverride: Bool? = nil,
        isActivationNoise: Bool = false,
        framePreImage: CGImage? = nil,
        framePostImage: CGImage? = nil
    ) {
        self.stepId = stepId
        self.index = index
        self.timestampMs = timestampMs
        self.gesture = gesture
        self.modifiers = modifiers
        self.framePrePath = framePrePath
        self.framePostPath = framePostPath
        self.frameSizePx = frameSizePx
        self.scaleFactor = max(scaleFactor, 1.0)
        self.windowContext = windowContext
        self.pointerNorm = pointerNorm
        self.dragEndNorm = dragEndNorm
        self.targetRectNorm = targetRectNorm
        self.siblingRectsNorm = siblingRectsNorm
        self.semantics = semantics
        self.sensitiveRectsNorm = sensitiveRectsNorm
        self.customTitle = customTitle
        self.customFocusNorm = customFocusNorm
        self.viewModeOverride = viewModeOverride
        self.showCursorOverride = showCursorOverride
        self.isActivationNoise = isActivationNoise
        self.framePreImage = framePreImage
        self.framePostImage = framePostImage
    }

    /// Logical size of `framePre` in points (`frameSizePx / scaleFactor`).
    public var frameSizePt: CGSize {
        CGSize(
            width: frameSizePx.width / max(scaleFactor, 1.0),
            height: frameSizePx.height / max(scaleFactor, 1.0)
        )
    }

    /// Resolved display title (user/AI override if non-empty, otherwise deterministic Chinese copy).
    public var resolvedTitle: String {
        if let custom = customTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
        }
        return CopyGenerator.generateTitle(for: self)
    }
}

/// Supported film frame aspect ratios.
public enum FilmAspectRatio: String, Codable, Sendable, CaseIterable, Identifiable {
    case ratio16x10 = "16:10"
    case ratio4x3 = "4:3"

    public var id: String { rawValue }

    /// Logical viewport size in points (rendered at `@2x` -> `1440×900px` or `1440×1080px`).
    public var viewportSizePt: CGSize {
        switch self {
        case .ratio16x10:
            return CGSize(width: 720, height: 450)
        case .ratio4x3:
            return CGSize(width: 720, height: 540)
        }
    }

    public var aspectRatioValue: CGFloat {
        viewportSizePt.width / viewportSizePt.height
    }

    public var displayName: String {
        switch self {
        case .ratio16x10: return "16:10 宽幅"
        case .ratio4x3: return "4:3 竖流"
        }
    }
}

/// Four curated poster themes.
public enum FilmThemeID: String, Codable, Sendable, CaseIterable, Identifiable {
    case darkroomSilver
    case fujiWarmWhite
    case auroraStudio
    case minimalDocWhite

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .darkroomSilver: return "暗房银盐"
        case .fujiWarmWhite: return "富士暖白"
        case .auroraStudio: return "极光工作室"
        case .minimalDocWhite: return "极简文档白"
        }
    }

    public var subtitle: String {
        switch self {
        case .darkroomSilver: return "深炭胶片 · 齿孔琥珀"
        case .fujiWarmWhite: return "暖白纸感 · 深青焦点"
        case .auroraStudio: return "极光渐变 · 亮青聚光"
        case .minimalDocWhite: return "纯净文档 · 高对比黑边"
        }
    }
}
