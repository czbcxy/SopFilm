import AppKit
import CoreGraphics
import CoreImage
import CoreMedia
import Foundation
import ScreenCaptureKit

/// Manages 18fps `ScreenCaptureKit` (`SCStream`) capture across connected displays,
/// with `showsCursor = false` and our own application's windows excluded via `SCContentFilter`.
/// Captured frames are pushed directly into `FrameRingBuffer` for instant `t - ~100ms` lookup.
public final class ScreenStreamCapture: NSObject, @unchecked Sendable {

    private let ringBuffer: FrameRingBuffer
    private let sampleQueue = DispatchQueue(label: "com.sopfilm.sck-sample-queue", qos: .userInteractive)
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private let lock = NSLock()

    private var activeStreams: [(displayID: CGDirectDisplayID, stream: SCStream, output: StreamOutputProxy)] = []

    public init(ringBuffer: FrameRingBuffer) {
        self.ringBuffer = ringBuffer
        super.init()
    }

    /// Starts streaming all currently connected displays, excluding SopFilm's own windows.
    /// Rolls back and stops any already-started streams if a subsequent display fails to start.
    public func start() async throws {
        stop()
        ringBuffer.clear()

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownBundleId = Bundle.main.bundleIdentifier

        let excludedApps = content.applications.filter { app in
            if app.processID == ownPID { return true }
            if let ownBundleId, !ownBundleId.isEmpty, app.bundleIdentifier == ownBundleId {
                return true
            }
            return false
        }

        var started: [(CGDirectDisplayID, SCStream, StreamOutputProxy)] = []

        do {
            for display in content.displays {
                let displayID = display.displayID
                let displayFramePt = CGDisplayBounds(displayID)
                let scaleFactor = Self.backingScaleFactor(for: displayID, fallbackDisplayWidth: display.width)

                let filter = SCContentFilter(
                    display: display,
                    excludingApplications: excludedApps,
                    exceptingWindows: []
                )

                let config = SCStreamConfiguration()
                config.width = max(Int((displayFramePt.width * scaleFactor).rounded()), 1)
                config.height = max(Int((displayFramePt.height * scaleFactor).rounded()), 1)
                config.minimumFrameInterval = CMTime(value: 1, timescale: 18) // ~18fps
                config.queueDepth = 4
                config.showsCursor = false
                config.capturesAudio = false
                config.pixelFormat = kCVPixelFormatType_32BGRA

                let proxy = StreamOutputProxy(
                    displayID: displayID,
                    displayFramePt: displayFramePt,
                    scaleFactor: scaleFactor,
                    ciContext: ciContext,
                    ringBuffer: ringBuffer
                )

                let stream = SCStream(filter: filter, configuration: config, delegate: nil)
                try stream.addStreamOutput(proxy, type: .screen, sampleHandlerQueue: sampleQueue)
                try await stream.startCapture()
                started.append((displayID, stream, proxy))
            }
        } catch {
            // Roll back all previously started streams to prevent capture leaks on partial failure.
            for (_, stream, _) in started {
                try? await stream.stopCapture()
            }
            started.removeAll()
            ringBuffer.clear()
            throw error
        }

        lock.withLock {
            activeStreams = started
        }
    }

    public func stop() {
        let streams = lock.withLock { () -> [(CGDirectDisplayID, SCStream, StreamOutputProxy)] in
            let current = activeStreams
            activeStreams.removeAll()
            return current
        }

        for (_, stream, _) in streams {
            stream.stopCapture { _ in }
        }
    }

    private static func backingScaleFactor(for displayID: CGDirectDisplayID, fallbackDisplayWidth: Int) -> CGFloat {
        if let mode = CGDisplayCopyDisplayMode(displayID) {
            let pixelW = CGFloat(mode.pixelWidth)
            let pointW = CGFloat(mode.width)
            if pointW > 0 {
                let ratio = pixelW / pointW
                if ratio >= 1.0 && ratio <= 4.0 {
                    return ratio
                }
            }
        }
        let bounds = CGDisplayBounds(displayID)
        if bounds.width > 0 && fallbackDisplayWidth > 0 {
            let ratio = CGFloat(fallbackDisplayWidth) / bounds.width
            if ratio >= 1.0 && ratio <= 4.0 {
                return ratio
            }
        }
        return 2.0
    }
}

private final class StreamOutputProxy: NSObject, SCStreamOutput, @unchecked Sendable {
    let displayID: CGDirectDisplayID
    let displayFramePt: CGRect
    let scaleFactor: CGFloat
    let ciContext: CIContext
    let ringBuffer: FrameRingBuffer

    init(
        displayID: CGDirectDisplayID,
        displayFramePt: CGRect,
        scaleFactor: CGFloat,
        ciContext: CIContext,
        ringBuffer: FrameRingBuffer
    ) {
        self.displayID = displayID
        self.displayFramePt = displayFramePt
        self.scaleFactor = scaleFactor
        self.ciContext = ciContext
        self.ringBuffer = ringBuffer
    }

    func stream(
        _ stream: SCStream,
        didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        guard type == .screen,
              CMSampleBufferIsValid(sampleBuffer),
              let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer)
        else {
            return
        }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
           let statusRaw = attachments.first?[.status] as? Int,
           let status = SCFrameStatus(rawValue: statusRaw),
           status != .complete
        {
            return
        }

        let ciImage = CIImage(cvImageBuffer: imageBuffer)
        let extent = ciImage.extent
        guard extent.width > 0, extent.height > 0,
              let cgImage = ciContext.createCGImage(ciImage, from: extent)
        else {
            return
        }

        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let frame = TimestampedFrame(
            timestampMs: nowMs,
            image: cgImage,
            displayID: displayID,
            displayFramePt: displayFramePt,
            scaleFactor: scaleFactor
        )
        ringBuffer.push(frame)
    }
}
