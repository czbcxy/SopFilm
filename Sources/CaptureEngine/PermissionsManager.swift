import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// Snapshot of macOS privacy permissions needed by CaptureEngine.
public struct PermissionStatus: Equatable, Sendable {
    public var screenRecordingGranted: Bool
    public var accessibilityGranted: Bool

    public var isFullyAuthorized: Bool {
        screenRecordingGranted && accessibilityGranted
    }

    public init(screenRecordingGranted: Bool, accessibilityGranted: Bool) {
        self.screenRecordingGranted = screenRecordingGranted
        self.accessibilityGranted = accessibilityGranted
    }
}

/// Checks and requests Screen Recording & Accessibility permissions with direct System Settings deep links.
public enum PermissionsManager {

    public static func currentStatus() -> PermissionStatus {
        let screenOK = CGPreflightScreenCaptureAccess()
        let axOK = AXIsProcessTrusted()
        return PermissionStatus(
            screenRecordingGranted: screenOK,
            accessibilityGranted: axOK
        )
    }

    /// Triggers the native macOS Screen Recording permission prompt if not yet granted.
    @discardableResult
    public static func requestScreenRecording() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    /// Triggers the native macOS Accessibility trust dialog.
    @discardableResult
    public static func requestAccessibilityPrompt() -> Bool {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        let options = [key: kCFBooleanTrue as Any] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    @MainActor
    public static func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    @MainActor
    public static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
