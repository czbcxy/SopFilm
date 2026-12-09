import CoreGraphics
import Foundation

/// A timestamped display frame stored in the pre-click ring buffer.
public struct TimestampedFrame: Sendable {
    public let timestampMs: Int64
    public let image: CGImage
    public let displayID: CGDirectDisplayID
    /// Display bounds in global Quartz logical points (top-left origin of primary display).
    public let displayFramePt: CGRect
    public let scaleFactor: CGFloat

    public var frameSizePx: CGSize {
        CGSize(width: image.width, height: image.height)
    }

    public init(
        timestampMs: Int64,
        image: CGImage,
        displayID: CGDirectDisplayID,
        displayFramePt: CGRect,
        scaleFactor: CGFloat
    ) {
        self.timestampMs = timestampMs
        self.image = image
        self.displayID = displayID
        self.displayFramePt = displayFramePt
        self.scaleFactor = max(scaleFactor, 1.0)
    }
}

/// Lock-protected circular frame buffer keeping the latest N frames (~450ms at 18fps) per display.
/// Enables instant `mouseDown` lookup of `Frame_Pre` at `t - ~100ms` so ephemeral menus/popovers
/// are preserved before they close.
public final class FrameRingBuffer: @unchecked Sendable {

    private let capacity: Int
    private let lock = NSLock()
    private var framesByDisplay: [CGDirectDisplayID: [TimestampedFrame]] = [:]

    public init(capacity: Int = 8) {
        self.capacity = max(capacity, 2)
    }

    /// Appends a newly captured frame for its display, evicting the oldest frame beyond capacity.
    public func push(_ frame: TimestampedFrame) {
        lock.lock()
        defer { lock.unlock() }

        var list = framesByDisplay[frame.displayID] ?? []
        list.append(frame)
        if list.count > capacity {
            list.removeFirst(list.count - capacity)
        }
        framesByDisplay[frame.displayID] = list
    }

    /// Retrieves the frame closest to `targetTimestampMs` for the display containing `globalPointPt`.
    /// When `preferBeforeOrAt` is true, prefers frames `<= targetTimestampMs` to lock clean `Frame_Pre`.
    public func frame(
        forGlobalPointPt globalPointPt: CGPoint,
        closestTo targetTimestampMs: Int64,
        preferBeforeOrAt: Bool = true
    ) -> TimestampedFrame? {
        lock.lock()
        defer { lock.unlock() }

        // Find display whose bounds contain the click point; fallback to nearest display.
        let matchingDisplayID: CGDirectDisplayID? = {
            for (displayID, list) in framesByDisplay {
                if let sample = list.last, sample.displayFramePt.contains(globalPointPt) {
                    return displayID
                }
            }
            return framesByDisplay.keys.first
        }()

        guard let displayID = matchingDisplayID,
              let list = framesByDisplay[displayID],
              !list.isEmpty
        else {
            return nil
        }

        if preferBeforeOrAt {
            let earlier = list.filter { $0.timestampMs <= targetTimestampMs }
            if let bestEarlier = earlier.min(by: {
                abs($0.timestampMs - targetTimestampMs) < abs($1.timestampMs - targetTimestampMs)
            }) {
                return bestEarlier
            }
        }

        return list.min(by: {
            abs($0.timestampMs - targetTimestampMs) < abs($1.timestampMs - targetTimestampMs)
        })
    }

    /// Returns the most recent frame for a given display (or any display if nil).
    public func latestFrame(for displayID: CGDirectDisplayID? = nil) -> TimestampedFrame? {
        lock.lock()
        defer { lock.unlock() }

        if let displayID {
            return framesByDisplay[displayID]?.last
        }
        return framesByDisplay.values.compactMap(\.last).max(by: { $0.timestampMs < $1.timestampMs })
    }

    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        framesByDisplay.removeAll()
    }
}
