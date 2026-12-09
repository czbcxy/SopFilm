import CaptureEngine
import CoreGraphics
import FilmRenderer
import FramingCore
import XCTest

final class FilmRendererTests: XCTestCase {

    func testSingleFrameAndLongStripRenderAcrossAllThemesAndAspectRatios() throws {
        let steps = DemoSampleGenerator.generateDemoSteps()
        XCTAssertEqual(steps.count, 4)

        let frameRenderer = FilmFrameRenderer()
        let stripExporter = FilmLongStripExporter(frameRenderer: frameRenderer)

        var themeDigests: [FilmThemeID: [UInt8]] = [:]

        for theme in FilmThemeID.allCases {
            for ratio in FilmAspectRatio.allCases {
                let options = FilmRenderOptions(theme: theme, aspectRatio: ratio, scale: 2.0)

                // 1. Validate raw @2x viewport size (1440x900 for 16:10, 1440x1080 for 4:3)
                let vpImage = try XCTUnwrap(frameRenderer.renderViewportOnly(step: steps[0], options: options))
                XCTAssertEqual(vpImage.width, Int(options.viewportSizePx.width))
                XCTAssertEqual(vpImage.height, Int(options.viewportSizePx.height))

                // 2. Validate full 5-layer single frame card @2x dimensions
                let cardImage = try XCTUnwrap(
                    frameRenderer.renderFrameCard(step: steps[1], totalSteps: steps.count, options: options)
                )
                XCTAssertEqual(cardImage.width, Int(options.cardSizePx.width))
                XCTAssertEqual(cardImage.height, Int(options.cardSizePx.height))

                if ratio == .ratio16x10 {
                    themeDigests[theme] = sampleCornerPixels(cardImage)
                }

                // 3. Validate PNG encoding magic bytes (`89 50 4E 47 0D 0A 1A 0A`)
                let cardPNG = try XCTUnwrap(FilmLongStripExporter.encodePNG(cardImage))
                XCTAssertTrue(cardPNG.count > 10_000, "Rendered @2x PNG should have substantial content")
                XCTAssertEqual(Array(cardPNG.prefix(8)), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
            }
        }

        // Verify all 4 themes produce visually distinct poster boards.
        let uniqueCornerColors = Set(themeDigests.values)
        XCTAssertEqual(uniqueCornerColors.count, 4, "Each of the 4 curated themes must render a distinct visual palette")

        // 4. Validate multi-step vertical long-strip @2x dimensions & valid PNG output
        let stripOpts = FilmRenderOptions(theme: .darkroomSilver, aspectRatio: .ratio16x10, scale: 2.0)
        let expectedStripSize = FilmLongStripExporter.expectedStripSizePx(stepCount: steps.count, options: stripOpts)
        let stripImg = try XCTUnwrap(
            stripExporter.renderLongStrip(steps: steps, documentTitle: "集成测试指南", options: stripOpts)
        )
        XCTAssertEqual(stripImg.width, Int(expectedStripSize.width))
        XCTAssertEqual(stripImg.height, Int(expectedStripSize.height))

        let stripPNG = try XCTUnwrap(
            stripExporter.exportLongStripPNGData(steps: steps, documentTitle: "集成测试指南", options: stripOpts)
        )
        XCTAssertEqual(Array(stripPNG.prefix(8)), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        XCTAssertGreaterThan(stripPNG.count, 50_000)
    }

    private func sampleCornerPixels(_ image: CGImage) -> [UInt8] {
        var pixel = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        if let crop = image.cropping(to: CGRect(x: 4, y: 4, width: 1, height: 1)) {
            ctx.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return pixel
    }
}
