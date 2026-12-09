import CaptureEngine
import FilmRenderer
import FramingCore
import XCTest

final class InteractiveHTMLExporterTests: XCTestCase {

    func testSelfContainedInteractiveHTMLExportHasZeroExternalLinksAndCompleteData() {
        let steps = DemoSampleGenerator.generateDemoSteps()
        let exporter = InteractiveHTMLExporter()
        let options = FilmRenderOptions(theme: .auroraStudio, aspectRatio: .ratio16x10, scale: 2.0)

        let html = exporter.exportHTML(
            steps: steps,
            documentTitle: "CloudSail 发布指南",
            options: options
        )

        // 1. Valid HTML5 skeleton + inline CSS & JS
        XCTAssertTrue(html.contains("<!DOCTYPE html>"))
        XCTAssertTrue(html.contains("<style>"))
        XCTAssertTrue(html.contains("<script id=\"sop-film-data\" type=\"application/json\">"))
        XCTAssertTrue(html.contains("ArrowLeft"))
        XCTAssertTrue(html.contains("ArrowRight"))

        // 2. Zero external HTTP/HTTPS resource links or CDNs
        XCTAssertFalse(html.contains("http://"), "Self-contained HTML must not contain http:// links")
        XCTAssertFalse(html.contains("https://"), "Self-contained HTML must not contain https:// links")
        XCTAssertFalse(html.contains("<script src="), "No external script tags allowed")
        XCTAssertFalse(html.contains("<link rel=\"stylesheet\""), "No external stylesheets allowed")

        // 3. Contains embedded base64 PNG frames, context thumbnails, and every step title
        XCTAssertTrue(html.contains("data:image/png;base64,"))
        XCTAssertTrue(html.contains("data:image/jpeg;base64,"))
        for step in steps {
            XCTAssertTrue(
                html.contains(step.resolvedTitle),
                "Exported HTML must contain step title: \(step.resolvedTitle)"
            )
        }
    }

    func testHTMLExporterPreventsScriptInjectionAndPreservesPayloadText() throws {
        let maliciousPayload = "</SCRIPT><script>alert(1)</script><!--comment-->"
        var step = DemoSampleGenerator.generateDemoSteps()[0]
        step.windowContext.windowTitle = "Title \(maliciousPayload)"
        step.windowContext.appName = "App \(maliciousPayload)"
        step.customTitle = "Step \(maliciousPayload)"

        let exporter = InteractiveHTMLExporter()
        let html = exporter.exportHTML(
            steps: [step],
            documentTitle: "Doc \(maliciousPayload)",
            options: FilmRenderOptions(theme: .darkroomSilver, aspectRatio: .ratio16x10, scale: 1.0)
        )

        // Extract the JSON block inside `<script id="sop-film-data" type="application/json">...</script>`.
        let startMarker = "<script id=\"sop-film-data\" type=\"application/json\">"
        let startRange = try XCTUnwrap(html.range(of: startMarker))
        let afterStart = html[startRange.upperBound...]
        let endRange = try XCTUnwrap(afterStart.range(of: "</script>"))
        let jsonSlice = String(afterStart[..<endRange.lowerBound])

        // Case-insensitive check: NO raw `</script` or `<!--` or `<script` may appear inside JSON data block.
        XCTAssertFalse(jsonSlice.lowercased().contains("</script"), "JSON payload must never contain unescaped </script")
        XCTAssertFalse(jsonSlice.lowercased().contains("<script"), "JSON payload must never contain unescaped <script")
        XCTAssertFalse(jsonSlice.contains("<!--"), "JSON payload must never contain unescaped HTML comment opener")

        // Count total `</script>` tags in entire document (case-insensitive): must be exactly 2 (data + viewer script).
        let lowered = html.lowercased()
        let scriptCloseCount = lowered.components(separatedBy: "</script").count - 1
        XCTAssertEqual(scriptCloseCount, 2, "Only the 2 legitimate </script> tags may exist in exported HTML")

        // Ensure JSON still parses cleanly and preserves the exact original text!
        let parsed = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(jsonSlice.utf8)) as? [[String: Any]])
        XCTAssertEqual(parsed.count, 1)
        XCTAssertEqual(parsed[0]["title"] as? String, "Step \(maliciousPayload)")
        XCTAssertEqual(parsed[0]["appName"] as? String, "App \(maliciousPayload)")
        XCTAssertEqual(parsed[0]["windowTitle"] as? String, "Title \(maliciousPayload)")
    }

    func testZeroStepAndSingleStepExportBoundaries() throws {
        let frameRenderer = FilmFrameRenderer()
        let stripExporter = FilmLongStripExporter(frameRenderer: frameRenderer)
        let htmlExporter = InteractiveHTMLExporter(frameRenderer: frameRenderer)
        let opts = FilmRenderOptions(theme: .minimalDocWhite, aspectRatio: .ratio16x10, scale: 2.0)

        // 0-step boundary
        XCTAssertEqual(FilmLongStripExporter.expectedStripSizePx(stepCount: 0, options: opts), .zero)
        XCTAssertNil(stripExporter.renderLongStrip(steps: [], options: opts))
        XCTAssertNil(stripExporter.exportLongStripPNGData(steps: [], options: opts))

        let emptyHTML = htmlExporter.exportHTML(steps: [], documentTitle: "空胶片", options: opts)
        XCTAssertTrue(emptyHTML.contains("<!DOCTYPE html>"))
        XCTAssertTrue(emptyHTML.contains("<script id=\"sop-film-data\" type=\"application/json\">[]</script>"))

        // 1-step boundary
        let singleStep = [DemoSampleGenerator.generateDemoSteps()[0]]
        let expectedSingleSize = FilmLongStripExporter.expectedStripSizePx(stepCount: 1, options: opts)
        let singleImg = try XCTUnwrap(stripExporter.renderLongStrip(steps: singleStep, options: opts))
        XCTAssertEqual(singleImg.width, Int(expectedSingleSize.width))
        XCTAssertEqual(singleImg.height, Int(expectedSingleSize.height))

        let singleHTML = htmlExporter.exportHTML(steps: singleStep, documentTitle: "单步胶片", options: opts)
        XCTAssertTrue(singleHTML.contains("共 1 步"))
        XCTAssertTrue(singleHTML.contains("data:image/png;base64,"))
    }
}
