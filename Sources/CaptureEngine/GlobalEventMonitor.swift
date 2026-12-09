import CoreGraphics
import Foundation
import FramingCore

/// Low-latency read-only pointer & modifier event tap (`CGEvent.tapCreate` with `.listenOnly`).
/// Never intercepts, mutates, or delays system mouse/keyboard input.
public final class GlobalEventMonitor: @unchecked Sendable {

    public typealias MouseDownHandler = @Sendable (_ timestampMs: Int64, _ globalPointPt: CGPoint, _ isRightButton: Bool, _ modifiers: [String]) -> Void
    public typealias MouseUpHandler = @Sendable (_ action: RawPointerAction) -> Void

    private let lock = NSLock()
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var tapThread: Thread?
    private var tapRunLoop: CFRunLoop?

    private var activeDownTimestampMs: Int64?
    private var activeDownPointPt: CGPoint?
    private var activeDownIsRight: Bool = false
    private var activeDownModifiers: [String] = []
    private var lastKeyShortcut: (timestampMs: Int64, symbols: [String])?

    private let onMouseDown: MouseDownHandler
    private let onMouseUp: MouseUpHandler

    public init(
        onMouseDown: @escaping MouseDownHandler,
        onMouseUp: @escaping MouseUpHandler
    ) {
        self.onMouseDown = onMouseDown
        self.onMouseUp = onMouseUp
    }

    deinit {
        stop()
    }

    /// Starts the passive `.listenOnly` CGEventTap on a dedicated high-priority run loop thread.
    /// Returns `false` if Accessibility permission is not yet granted.
    @discardableResult
    public func start() -> Bool {
        stop()

        let mask: CGEventMask =
            (1 << CGEventType.leftMouseDown.rawValue)
            | (1 << CGEventType.leftMouseUp.rawValue)
            | (1 << CGEventType.rightMouseDown.rawValue)
            | (1 << CGEventType.rightMouseUp.rawValue)
            | (1 << CGEventType.keyDown.rawValue)

        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let monitor = Unmanaged<GlobalEventMonitor>.fromOpaque(refcon).takeUnretainedValue()
                monitor.handle(type: type, event: event)
                return Unmanaged.passUnretained(event)
            },
            userInfo: userInfo
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)

        lock.lock()
        self.eventTap = tap
        self.runLoopSource = source
        lock.unlock()

        let thread = Thread { [weak self] in
            guard let self else { return }
            let rl = CFRunLoopGetCurrent()
            self.lock.lock()
            self.tapRunLoop = rl
            let localSource = self.runLoopSource
            let localTap = self.eventTap
            self.lock.unlock()

            guard let localSource, let localTap else { return }
            CFRunLoopAddSource(rl, localSource, .commonModes)
            CGEvent.tapEnable(tap: localTap, enable: true)
            CFRunLoopRun()
        }
        thread.name = "com.sopfilm.event-tap"
        thread.qualityOfService = .userInteractive

        lock.lock()
        self.tapThread = thread
        lock.unlock()

        thread.start()
        return true
    }

    public func stop() {
        lock.lock()
        let tap = eventTap
        let rl = tapRunLoop
        let source = runLoopSource
        eventTap = nil
        tapRunLoop = nil
        runLoopSource = nil
        tapThread = nil
        activeDownTimestampMs = nil
        activeDownPointPt = nil
        lock.unlock()

        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let rl, let source {
            CFRunLoopRemoveSource(rl, source, .commonModes)
            CFRunLoopStop(rl)
        }
        if let tap {
            CFMachPortInvalidate(tap)
        }
    }

    private func handle(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            lock.lock()
            let tap = eventTap
            lock.unlock()
            if let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return
        }

        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

        switch type {
        case .keyDown:
            let mods = Self.extractModifiers(from: event.flags)
            if !mods.isEmpty, let keyChar = Self.extractKeyCharacter(from: event) {
                lock.lock()
                lastKeyShortcut = (nowMs, mods + [keyChar])
                lock.unlock()
            }

        case .leftMouseDown, .rightMouseDown:
            let point = event.location
            let isRight = (type == .rightMouseDown)
            var mods = Self.extractModifiers(from: event.flags)

            lock.lock()
            if mods.isEmpty, let recent = lastKeyShortcut, (nowMs - recent.timestampMs) <= 1200 {
                mods = recent.symbols
            }
            activeDownTimestampMs = nowMs
            activeDownPointPt = point
            activeDownIsRight = isRight
            activeDownModifiers = mods
            lock.unlock()

            onMouseDown(nowMs, point, isRight, mods)

        case .leftMouseUp, .rightMouseUp:
            let upPoint = event.location
            let isRight = (type == .rightMouseUp)

            lock.lock()
            let downTs = activeDownTimestampMs ?? nowMs
            let downPt = activeDownPointPt ?? upPoint
            let downRight = activeDownIsRight || isRight
            let mods = activeDownModifiers
            activeDownTimestampMs = nil
            activeDownPointPt = nil
            activeDownModifiers = []
            lock.unlock()

            let action = RawPointerAction(
                downTimestampMs: downTs,
                upTimestampMs: nowMs,
                downPointPt: downPt,
                upPointPt: upPoint,
                isRightButton: downRight,
                modifiers: mods
            )
            onMouseUp(action)

        default:
            break
        }
    }

    private static func extractModifiers(from flags: CGEventFlags) -> [String] {
        var result: [String] = []
        if flags.contains(.maskControl) { result.append("⌃") }
        if flags.contains(.maskAlternate) { result.append("⌥") }
        if flags.contains(.maskShift) { result.append("⇧") }
        if flags.contains(.maskCommand) { result.append("⌘") }
        return result
    }

    private static func extractKeyCharacter(from event: CGEvent) -> String? {
        var length: Int = 0
        var chars = [UniChar](repeating: 0, count: 4)
        event.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &length, unicodeString: &chars)
        guard length > 0 else { return nil }
        let str = String(utf16CodeUnits: chars, count: length).uppercased()
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.unicodeScalars.allSatisfy({ $0.value >= 32 && $0.value <= 126 }) else {
            return nil
        }
        return trimmed
    }
}
