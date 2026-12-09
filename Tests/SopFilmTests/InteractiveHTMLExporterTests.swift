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
}
