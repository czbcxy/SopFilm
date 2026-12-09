import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import FramingCore

/// Result of the 3-tier UI control & window hit-testing pipeline.
public struct InspectedElementResult: Sendable {
    public var windowContext: WindowContext
    public var targetRectNorm: NormalizedTargetRect
    public var siblingRectsNorm: [CGRect]
    public var semantics: ElementSemantics
    public var secureFieldRectsNorm: [CGRect]

    public init(
        windowContext: WindowContext,
        targetRectNorm: NormalizedTargetRect,
        siblingRectsNorm: [CGRect],
        semantics: ElementSemantics,
        secureFieldRectsNorm: [CGRect] = []
    ) {
        self.windowContext = windowContext
        self.targetRectNorm = targetRectNorm
        self.siblingRectsNorm = siblingRectsNorm
        self.semantics = semantics
        self.secureFieldRectsNorm = secureFieldRectsNorm
    }
}

/// Three-tier UI target & window acquisition running on a dedicated serial queue with `0.08s` AX timeout:
/// 1. Top-most window Z-Order hit-testing (`CGWindowListCopyWindowInfo`) excluding our own app.
/// 2. `AXUIElementCopyElementAtPosition` with Chromium/Electron wake-up (`AXManualAccessibility` / `AXEnhancedUserInterface`),
///    4-level parent promotion to interactive role whitelist, and sibling rect collection.
/// 3. Deterministic Sobel edge-gradient box fallback (`320×160pt` ROI), then `56pt`-radius focus box.
public final class AccessibilityInspector: @unchecked Sendable {

    private let queue = DispatchQueue(label: "com.sopfilm.ax-inspector", qos: .userInteractive)
    private let axTimeoutSeconds: Float = 0.08
    private let maxParentClimbLevels = 4

    /// Interactive role whitelist prioritized when climbing `AXParent`.
    private static let interactiveRoles: Set<String> = [
        "AXButton",
        "AXMenuItem",
        "AXTab",
        "AXCheckBox",
        "AXRadioButton",
        "AXPopUpButton",
        "AXTextField",
        "AXTextArea",
        "AXSecureTextField",
        "AXComboBox",
        "AXLink"
    ]

    private static let rowCellRoles: Set<String> = [
        "AXRow",
        "AXCell"
    ]

    /// Known Chromium / Electron apps whose accessibility trees require explicit wake-up attributes.
    private static let chromiumElectronIdentifiers: [String] = [
        "com.google.Chrome",
        "com.microsoft.edgemac",
        "com.brave.Browser",
        "company.thebrowser.Browser",
        "com.vivaldi.Vivaldi",
        "com.microsoft.VSCode",
        "com.todesktop.",
        "com.electron.",
        "com.bytedance.feishu",
        "com.larksuite.",
        "notion.id",
        "com.tinyspeck.slackmacgap",
        "com.linear",
        "com.figma.Desktop",
        "md.obsidian",
        "com.hnc.Discord"
    ]

    private let ownPID = ProcessInfo.processInfo.processIdentifier

    public init() {}

    /// Lightweight representation of an on-screen window entry ordered front-to-back by Z-order.
    public struct WindowLayerEntry: Equatable, Sendable {
        public let ownerPID: pid_t
        public let layer: Int
        public let alpha: Double
        public let boundsPt: CGRect

        public init(ownerPID: pid_t, layer: Int = 0, alpha: Double = 1.0, boundsPt: CGRect) {
            self.ownerPID = ownerPID
            self.layer = layer
            self.alpha = alpha
            self.boundsPt = boundsPt
        }
    }

    /// Deterministic Z-order check: returns `true` when the topmost visible window containing
    /// `globalPointPt` belongs to `ownPID` (e.g., SopFilm's floating HUD or Workbench window).
    /// Prevents clicks on SopFilm's own UI from creating ghost steps on underlying applications.
    public static func isPointInsideOwnWindow(
        _ globalPointPt: CGPoint,
        windows: [WindowLayerEntry],
        ownPID: pid_t
    ) -> Bool {
        for win in windows {
            if win.alpha <= 0.05 { continue }
            if win.boundsPt.width < 16 || win.boundsPt.height < 16 { continue }
            if win.layer < 0 { continue }

            if win.boundsPt.contains(globalPointPt) {
                return win.ownerPID == ownPID
            }
        }
        return false
    }

    /// Live macOS check querying `CGWindowListCopyWindowInfo` in front-to-back Z-order to
    /// determine whether `globalPointPt` hits a visible window owned by the current SopFilm process.
    public static func isPointInsideOwnWindow(
        _ globalPointPt: CGPoint,
        ownPID: pid_t = ProcessInfo.processInfo.processIdentifier
    ) -> Bool {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowInfoList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }

        var entries: [WindowLayerEntry] = []
        entries.reserveCapacity(windowInfoList.count)
        for info in windowInfoList {
            guard let pidNum = info[kCGWindowOwnerPID as String] as? Int32,
                  let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary)
            else {
                continue
            }
            let layer = info[kCGWindowLayer as String] as? Int ?? 0
            let alpha = info[kCGWindowAlpha as String] as? Double ?? 1.0
            entries.append(WindowLayerEntry(ownerPID: pidNum, layer: layer, alpha: alpha, boundsPt: bounds))
        }

        return isPointInsideOwnWindow(globalPointPt, windows: entries, ownPID: ownPID)
    }

    /// Performs 3-tier hit-testing asynchronously on the dedicated serial AX queue.
    public func inspect(
        globalPointPt: CGPoint,
        displayFramePt: CGRect,
        framePreImage: CGImage?,
        frameSizePx: CGSize,
        scaleFactor: CGFloat
    ) async -> InspectedElementResult {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                let result = self.inspectSync(
                    globalPointPt: globalPointPt,
                    displayFramePt: displayFramePt,
                    framePreImage: framePreImage,
                    frameSizePx: frameSizePx,
                    scaleFactor: scaleFactor
                )
                continuation.resume(returning: result)
            }
        }
    }

    private func inspectSync(
        globalPointPt: CGPoint,
        displayFramePt: CGRect,
        framePreImage: CGImage?,
        frameSizePx: CGSize,
        scaleFactor: CGFloat
    ) -> InspectedElementResult {
        let pointerNorm = CoordinateNormalizer.normalizePoint(globalPointPt, inDisplayFramePt: displayFramePt)

        // Tier 1: Z-Order window lookup.
        let winHit = hitTestTopWindow(at: globalPointPt, fallbackFramePt: displayFramePt)
        let windowBoundsNorm = CoordinateNormalizer.normalizeRect(
            winHit.boundsPt,
            inDisplayFramePt: displayFramePt
        )
        let windowContext = WindowContext(
            appName: winHit.appName,
            bundleId: winHit.bundleId,
            windowTitle: winHit.windowTitle,
            windowBoundsNorm: windowBoundsNorm
        )

        let windowAreaPt = max(winHit.boundsPt.width * winHit.boundsPt.height, 1.0)

        // Tier 2: AXUIElement inspection (only when Accessibility is trusted and we have a target PID).
        if AXIsProcessTrusted(), let pid = winHit.pid, pid != ownPID {
            if let axResult = queryAccessibility(
                pid: pid,
                bundleId: winHit.bundleId,
                globalPointPt: globalPointPt,
                windowBoundsPt: winHit.boundsPt,
                windowAreaPt: windowAreaPt,
                displayFramePt: displayFramePt
            ) {
                return InspectedElementResult(
                    windowContext: windowContext,
                    targetRectNorm: axResult.targetRectNorm,
                    siblingRectsNorm: axResult.siblingRectsNorm,
                    semantics: axResult.semantics,
                    secureFieldRectsNorm: axResult.secureFieldRectsNorm
                )
            }
        }

        // Tier 3: Sobel edge-gradient closed box fallback, then 56pt-radius point fallback.
        let fallbackRect = SobelFallbackDetector.detectTargetRect(
            in: framePreImage,
            pointerNorm: pointerNorm,
            frameSizePx: frameSizePx,
            scaleFactor: scaleFactor
        )

        return InspectedElementResult(
            windowContext: windowContext,
            targetRectNorm: fallbackRect,
            siblingRectsNorm: [],
            semantics: ElementSemantics(role: "", rawLabel: "", isSecureField: false),
            secureFieldRectsNorm: []
        )
    }

    // MARK: - Tier 1: Window Z-Order Lookup

    private struct WindowHit {
        let pid: pid_t?
        let appName: String
        let bundleId: String
        let windowTitle: String
        let boundsPt: CGRect
    }

    private func hitTestTopWindow(at globalPointPt: CGPoint, fallbackFramePt: CGRect) -> WindowHit {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowInfoList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return WindowHit(
                pid: nil,
                appName: "桌面",
                bundleId: "com.apple.finder",
                windowTitle: "",
                boundsPt: fallbackFramePt
            )
        }

        for info in windowInfoList {
            guard let pidNum = info[kCGWindowOwnerPID as String] as? Int32 else { continue }
            if pidNum == ownPID { continue }

            // Skip system overlays, menu bar chrome (layer != 0) unless it's a popup menu (layer 101).
            let layer = info[kCGWindowLayer as String] as? Int ?? 0
            if layer < 0 || (layer > 0 && layer != 101 && layer != 25) {
                continue
            }

            let alpha = info[kCGWindowAlpha as String] as? Double ?? 1.0
            if alpha <= 0.05 { continue }

            guard let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  bounds.width >= 32, bounds.height >= 32,
                  bounds.contains(globalPointPt)
            else {
                continue
            }

            let ownerName = (info[kCGWindowOwnerName as String] as? String) ?? "未知应用"
            let title = (info[kCGWindowName as String] as? String) ?? ""
            let bundleId = NSRunningApplication(processIdentifier: pidNum)?.bundleIdentifier ?? ""

            return WindowHit(
                pid: pidNum,
                appName: ownerName,
                bundleId: bundleId,
                windowTitle: title,
                boundsPt: bounds
            )
        }

        return WindowHit(
            pid: nil,
            appName: "桌面",
            bundleId: "com.apple.finder",
            windowTitle: "",
            boundsPt: fallbackFramePt
        )
    }

    // MARK: - Tier 2: AXUIElement Hierarchy & Chromium Wake-up

    private struct AXQueryResult {
        let targetRectNorm: NormalizedTargetRect
        let siblingRectsNorm: [CGRect]
        let semantics: ElementSemantics
        let secureFieldRectsNorm: [CGRect]
    }

    private func queryAccessibility(
        pid: pid_t,
        bundleId: String,
        globalPointPt: CGPoint,
        windowBoundsPt: CGRect,
        windowAreaPt: CGFloat,
        displayFramePt: CGRect
    ) -> AXQueryResult? {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, axTimeoutSeconds)

        // Wake up Chromium / Electron accessibility trees on demand.
        if isChromiumOrElectron(bundleId: bundleId) {
            AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }

        var hitElement: AXUIElement?
        let status = AXUIElementCopyElementAtPosition(
            appElement,
            Float(globalPointPt.x),
            Float(globalPointPt.y),
            &hitElement
        )

        if status != .success || hitElement == nil {
            let sysWide = AXUIElementCreateSystemWide()
            AXUIElementSetMessagingTimeout(sysWide, axTimeoutSeconds)
            _ = AXUIElementCopyElementAtPosition(
                sysWide,
                Float(globalPointPt.x),
                Float(globalPointPt.y),
                &hitElement
            )
        }

        guard let startElement = hitElement else { return nil }

        // Climb up AXParent up to 4 levels to promote to an interactive role.
        let chosenElement = promoteToInteractiveElement(
            from: startElement,
            windowAreaPt: windowAreaPt
        )

        let role = copyStringAttribute(chosenElement, "AXRole") ?? ""
        let subrole = copyStringAttribute(chosenElement, "AXSubrole") ?? ""
        let isSecure = role == "AXSecureTextField" || subrole == "AXSecureTextField"
        let label = extractBestLabel(from: chosenElement)

        guard let rectPt = copyFrame(chosenElement) else {
            return nil
        }

        // Validate element bounds: must be >= 8×8pt and <= 45% of window area.
        let areaPt = rectPt.width * rectPt.height
        let isValidSize = rectPt.width >= 8.0
            && rectPt.height >= 8.0
            && (areaPt / windowAreaPt) <= 0.45

        guard isValidSize else {
            return nil
        }

        let targetRectNorm = NormalizedTargetRect(
            rect: CoordinateNormalizer.normalizeRect(rectPt, inDisplayFramePt: displayFramePt),
            source: .ax
        )

        // Collect immediate sibling rects for anti-bisection framing & any sibling secure fields.
        var siblingRectsNorm: [CGRect] = []
        var secureFieldRectsNorm: [CGRect] = []

        if let parent = copyElementAttribute(chosenElement, "AXParent"),
           let children = copyChildren(parent, limit: 40)
        {
            for child in children {
                guard let childRectPt = copyFrame(child),
                      childRectPt.width >= 8, childRectPt.height >= 8,
                      childRectPt.intersects(windowBoundsPt)
                else {
                    continue
                }
                let childNorm = CoordinateNormalizer.normalizeRect(childRectPt, inDisplayFramePt: displayFramePt)
                siblingRectsNorm.append(childNorm)

                let childRole = copyStringAttribute(child, "AXRole") ?? ""
                let childSubrole = copyStringAttribute(child, "AXSubrole") ?? ""
                if childRole == "AXSecureTextField" || childSubrole == "AXSecureTextField" {
                    secureFieldRectsNorm.append(childNorm)
                }
            }
        }

        return AXQueryResult(
            targetRectNorm: targetRectNorm,
            siblingRectsNorm: siblingRectsNorm,
            semantics: ElementSemantics(role: role, rawLabel: label, isSecureField: isSecure),
            secureFieldRectsNorm: secureFieldRectsNorm
        )
    }

    private func promoteToInteractiveElement(
        from start: AXUIElement,
        windowAreaPt: CGFloat
    ) -> AXUIElement {
        var current = start
        var bestFallback = start

        for _ in 0...maxParentClimbLevels {
            AXUIElementSetMessagingTimeout(current, axTimeoutSeconds)
            let role = copyStringAttribute(current, "AXRole") ?? ""
            let subrole = copyStringAttribute(current, "AXSubrole") ?? ""

            if Self.interactiveRoles.contains(role) || subrole == "AXSecureTextField" {
                return current
            }

            if Self.rowCellRoles.contains(role),
               let frame = copyFrame(current),
               (frame.width * frame.height) / windowAreaPt < 0.25
            {
                return current
            }

            if bestFallback === start, let frame = copyFrame(current), frame.width >= 12, frame.height >= 12 {
                bestFallback = current
            }

            guard let parent = copyElementAttribute(current, "AXParent") else {
                break
            }
            current = parent
        }

        return bestFallback
    }

    private func isChromiumOrElectron(bundleId: String) -> Bool {
        guard !bundleId.isEmpty else { return false }
        return Self.chromiumElectronIdentifiers.contains { prefix in
            bundleId.hasPrefix(prefix) || bundleId.localizedCaseInsensitiveContains("electron")
        }
    }

    // MARK: - AX Attribute Helpers

    private func copyStringAttribute(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard err == .success, let str = value as? String else { return nil }
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func copyElementAttribute(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard err == .success, let raw = value else { return nil }
        guard CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement)
    }

    private func copyChildren(_ element: AXUIElement, limit: Int) -> [AXUIElement]? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, "AXChildren" as CFString, &value)
        guard err == .success, let arr = value as? [AXUIElement] else { return nil }
        return Array(arr.prefix(limit))
    }

    private func copyFrame(_ element: AXUIElement) -> CGRect? {
        var posVal: CFTypeRef?
        var sizeVal: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, "AXPosition" as CFString, &posVal) == .success,
              AXUIElementCopyAttributeValue(element, "AXSize" as CFString, &sizeVal) == .success,
              let posAX = posVal, let sizeAX = sizeVal,
              CFGetTypeID(posAX) == AXValueGetTypeID(),
              CFGetTypeID(sizeAX) == AXValueGetTypeID()
        else {
            return nil
        }

        var point = CGPoint.zero
        var size = CGSize.zero
        let okPos = AXValueGetValue(posAX as! AXValue, .cgPoint, &point)
        let okSize = AXValueGetValue(sizeAX as! AXValue, .cgSize, &size)
        guard okPos, okSize, size.width > 0, size.height > 0 else { return nil }
        return CGRect(origin: point, size: size)
    }

    private func extractBestLabel(from element: AXUIElement) -> String {
        for attr in ["AXTitle", "AXDescription", "AXHelp", "AXPlaceholderValue", "AXValue"] {
            if let value = copyStringAttribute(element, attr), value.count <= 60 {
                return value
            }
        }
        return ""
    }
}
