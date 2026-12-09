import CaptureEngine
import CoreGraphics
import FramingCore
import XCTest

final class CaptureAndCopyTests: XCTestCase {

    func testFrameRingBufferLocksPreClickFrameAtMinus100ms() {
        let buffer = FrameRingBuffer(capacity: 8)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let displayFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)

        func makeTinyImage() -> CGImage {
            let ctx = CGContext(
                data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32,
                space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            return ctx.makeImage()!
        }

        // Push 10 frames spaced by 55ms (~18fps) from t=1000 to t=1495 (only latest 8 kept).
        for i in 0..<10 {
            let ts = Int64(1000 + i * 55)
            buffer.push(
                TimestampedFrame(
                    timestampMs: ts,
                    image: makeTinyImage(),
                    displayID: 1,
                    displayFramePt: displayFrame,
                    scaleFactor: 2.0
                )
            )
        }

        // Click at t=1500 -> target pre-frame t-100 = 1400 -> closest earlier frame should be 1385ms.
        let pre = buffer.frame(
            forGlobalPointPt: CGPoint(x: 500, y: 400),
            closestTo: 1400,
            preferBeforeOrAt: true
        )
        XCTAssertNotNil(pre)
        XCTAssertEqual(pre?.timestampMs, 1385)
    }

    func testCopyGeneratorDeterministicChineseTitlesAndShortcuts() {
        XCTAssertEqual(
            CopyGenerator.generateTitle(gesture: .click, role: "AXButton", rawLabel: "导出", index: 1),
            "点击「导出」按钮"
        )
        XCTAssertEqual(
            CopyGenerator.generateTitle(gesture: .click, role: "AXTextField", rawLabel: "API Key", index: 2),
            "输入「API Key」"
        )
        XCTAssertEqual(
            CopyGenerator.generateTitle(gesture: .doubleClick, role: "AXMenuItem", rawLabel: "高清长图", index: 3),
            "双击「高清长图」菜单项"
        )
        XCTAssertEqual(
            CopyGenerator.generateTitle(gesture: .click, role: "", rawLabel: "", index: 4),
            "点击第 4 步位置"
        )
        XCTAssertEqual(
            CopyGenerator.generateTitle(gesture: .click, role: "AXSecureTextField", rawLabel: "登录密码", index: 2, isSecureField: true),
            "输入「登录密码」"
        )
        XCTAssertEqual(CopyGenerator.formatShortcutCapsule(["⌘", "S"]), "⌘ + S")
        XCTAssertEqual(CopyGenerator.formatStepCounter(index: 1, total: 4), "01 / 04")
    }
}
