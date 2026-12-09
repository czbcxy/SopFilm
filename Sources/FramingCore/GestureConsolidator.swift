import CoreGraphics
import Foundation

/// Raw pointer press/release pair before gesture classification.
public struct RawPointerAction: Equatable, Sendable {
    public var downTimestampMs: Int64
    public var upTimestampMs: Int64
    public var downPointPt: CGPoint
    public var upPointPt: CGPoint
    public var isRightButton: Bool
    public var modifiers: [String]

    public init(
        downTimestampMs: Int64,
        upTimestampMs: Int64,
        downPointPt: CGPoint,
        upPointPt: CGPoint,
        isRightButton: Bool = false,
        modifiers: [String] = []
    ) {
        self.downTimestampMs = downTimestampMs
        self.upTimestampMs = upTimestampMs
        self.downPointPt = downPointPt
        self.upPointPt = upPointPt
        self.isRightButton = isRightButton
        self.modifiers = modifiers
    }
}

/// Pure deterministic gesture classification, double-click merging, and noise-click folding.
public enum GestureConsolidator {

    /// Double-click merge thresholds: `< 250ms` and `< 6pt`.
    public static let doubleClickMaxIntervalMs: Int64 = 250
    public static let doubleClickMaxDistancePt: CGFloat = 6.0

    /// Drag recognition thresholds: displacement `> 12pt` and duration `> 180ms`.
    public static let dragMinDistancePt: CGFloat = 12.0
    public static let dragMinDurationMs: Int64 = 180

    /// Window-activation noise click folding window: `500ms`.
    public static let activationNoiseWindowMs: Int64 = 500

    /// Classifies a single raw mouseDown..mouseUp action as `.click`, `.rightClick`, or `.drag`.
    public static func classifyAction(_ action: RawPointerAction) -> StepGesture {
        if action.isRightButton {
            return .rightClick
        }
        let duration = max(0, action.upTimestampMs - action.downTimestampMs)
        let displacement = hypot(
            action.upPointPt.x - action.downPointPt.x,
            action.upPointPt.y - action.downPointPt.y
        )
        if displacement > dragMinDistancePt && duration > dragMinDurationMs {
            return .drag
        }
        return .click
    }

    /// Checks whether a newly captured click should merge with the immediately preceding step
    /// into a `.doubleClick`.
    public static func shouldMergeAsDoubleClick(
        previous: SOPStepEvent,
        incoming: SOPStepEvent
    ) -> Bool {
        guard previous.gesture == .click, incoming.gesture == .click else {
            return false
        }
        let dt = incoming.timestampMs - previous.timestampMs
        guard dt >= 0 && dt < doubleClickMaxIntervalMs else {
            return false
        }
        let prevPt = CoordinateNormalizer.denormalizePointToLogical(
            previous.pointerNorm,
            frameSizePx: previous.frameSizePx,
            scaleFactor: previous.scaleFactor
        )
        let nextPt = CoordinateNormalizer.denormalizePointToLogical(
            incoming.pointerNorm,
            frameSizePx: incoming.frameSizePx,
            scaleFactor: incoming.scaleFactor
        )
        let dist = hypot(nextPt.x - prevPt.x, nextPt.y - prevPt.y)
        return dist < doubleClickMaxDistancePt
    }

    /// Checks whether `previous` was likely an empty/background click used solely to activate
    /// a window immediately before `incoming` clicked an interactive control within `500ms`.
    public static func isWindowActivationNoise(
        previous: SOPStepEvent,
        followedBy incoming: SOPStepEvent
    ) -> Bool {
        guard previous.gesture == .click else { return false }
        let dt = incoming.timestampMs - previous.timestampMs
        guard dt >= 0 && dt <= activationNoiseWindowMs else { return false }

        let prevLooksEmpty = previous.targetRectNorm.source == .pointFallback
            || (previous.semantics.rawLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !isInteractiveRole(previous.semantics.role))

        let nextIsInteractive = incoming.targetRectNorm.source == .ax
            || incoming.targetRectNorm.source == .dom
            || isInteractiveRole(incoming.semantics.role)
            || !incoming.semantics.rawLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        guard prevLooksEmpty && nextIsInteractive else {
            return false
        }

        // Same application/window or activating the target window.
        return previous.windowContext.bundleId == incoming.windowContext.bundleId
            || previous.windowContext.appName == incoming.windowContext.appName
    }

    /// Appends a new step into an existing step list, performing double-click merging,
    /// optional window-activation noise collapsing, and 1-based re-indexing.
    public static func appendAndConsolidate(
        existing: [SOPStepEvent],
        incoming: SOPStepEvent,
        collapseActivationNoise: Bool = true
    ) -> [SOPStepEvent] {
        var steps = existing

        if var last = steps.last {
            if shouldMergeAsDoubleClick(previous: last, incoming: incoming) {
                last.gesture = .doubleClick
                last.timestampMs = incoming.timestampMs
                if let postPath = incoming.framePostPath {
                    last.framePostPath = postPath
                }
                if let postImg = incoming.framePostImage {
                    last.framePostImage = postImg
                }
                if last.semantics.rawLabel.isEmpty && !incoming.semantics.rawLabel.isEmpty {
                    last.semantics = incoming.semantics
                }
                steps[steps.count - 1] = last
                return reindex(steps)
            }

            if isWindowActivationNoise(previous: last, followedBy: incoming) {
                if collapseActivationNoise {
                    steps.removeLast()
                } else {
                    last.isActivationNoise = true
                    steps[steps.count - 1] = last
                }
            }
        }

        steps.append(incoming)
        return reindex(steps)
    }

    /// Deterministically sorts raw captured steps by chronological `timestampMs` (preserving
    /// original order on equal timestamps) and folds double-clicks & activation noise sequentially.
    /// Guarantees consistent results even when async AX/Vision tasks finish out of order.
    public static func consolidate(
        steps rawSteps: [SOPStepEvent],
        collapseActivationNoise: Bool = true
    ) -> [SOPStepEvent] {
        let sorted = rawSteps
            .enumerated()
            .sorted { lhs, rhs in
                if lhs.element.timestampMs != rhs.element.timestampMs {
                    return lhs.element.timestampMs < rhs.element.timestampMs
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element)

        var consolidated: [SOPStepEvent] = []
        consolidated.reserveCapacity(sorted.count)
        for step in sorted {
            consolidated = appendAndConsolidate(
                existing: consolidated,
                incoming: step,
                collapseActivationNoise: collapseActivationNoise
            )
        }
        return consolidated
    }

    /// Re-indexes steps to 1..N sequentially.
    public static func reindex(_ steps: [SOPStepEvent]) -> [SOPStepEvent] {
        steps.enumerated().map { offset, item in
            var copy = item
            copy.index = offset + 1
            return copy
        }
    }

    private static func isInteractiveRole(_ role: String) -> Bool {
        switch role {
        case "AXButton", "AXMenuItem", "AXTab", "AXCheckBox", "AXRadioButton",
             "AXPopUpButton", "AXTextField", "AXTextArea", "AXSecureTextField",
             "AXComboBox", "AXLink", "AXRow", "AXCell":
            return true
        default:
            return false
        }
    }
}
