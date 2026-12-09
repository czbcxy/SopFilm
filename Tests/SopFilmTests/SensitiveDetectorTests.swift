import CoreGraphics
import FramingCore
import XCTest

final class SensitiveDetectorTests: XCTestCase {

    func testPatternClassificationForAllHighRiskSecretsAndPII() {
        XCTAssertEqual(SensitiveDetector.classifyText("OPENAI_KEY=sk-proj-9482AbCdEfGhIjKlMnOpQr")?.kind, .apiKey)
        XCTAssertEqual(SensitiveDetector.classifyText("token: ghp_1234567890abcdefGHIJKL")?.kind, .apiKey)
        XCTAssertEqual(SensitiveDetector.classifyText("AWS_ACCESS_KEY_ID=AKIAIOSFODNN7EXAMPLE")?.kind, .apiKey)
        XCTAssertEqual(SensitiveDetector.classifyText("Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.abcdef123456")?.kind, .token)
        XCTAssertEqual(
            SensitiveDetector.classifyText("eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U")?.kind,
            .token
        )
        XCTAssertEqual(SensitiveDetector.classifyText("联系邮箱 ops-admin@acme-cloud.io")?.kind, .email)
        XCTAssertEqual(SensitiveDetector.classifyText("手机号 13812345678")?.kind, .phone)
        XCTAssertEqual(SensitiveDetector.classifyText("身份证 11010519900307882X")?.kind, .idCard)
        XCTAssertEqual(SensitiveDetector.classifyText("卡号 6222 0210 0112 3456 789")?.kind, .bankCard)
        XCTAssertEqual(SensitiveDetector.classifyText("内网网关 192.168.10.42:8080")?.kind, .internalIP)

        // Benign UI labels must NOT trigger false positives.
        XCTAssertNil(SensitiveDetector.classifyText("新建工作流"))
        XCTAssertNil(SensitiveDetector.classifyText("导出为高清长图"))
        XCTAssertNil(SensitiveDetector.classifyText("版本 v2.4.1"))
    }

    func testClickedPrimaryButtonIsProtectedWhileSurroundingSecretsAreMasked() {
        let clickedButtonRect = CGRect(x: 0.70, y: 0.70, width: 0.12, height: 0.05)

        let ocrBoxes: [RecognizedTextBox] = [
            // Secret located elsewhere on screen -> MUST be masked.
            RecognizedTextBox(text: "sk-live-aBcDeFgHiJkLmNoPqR123", rectNorm: CGRect(x: 0.20, y: 0.20, width: 0.22, height: 0.03)),
            RecognizedTextBox(text: "ghp_AbCdEfGhIjKlMnOpQrStUv", rectNorm: CGRect(x: 0.20, y: 0.26, width: 0.22, height: 0.03)),
            RecognizedTextBox(text: "admin@company.com", rectNorm: CGRect(x: 0.20, y: 0.32, width: 0.16, height: 0.03)),
            RecognizedTextBox(text: "13912345678", rectNorm: CGRect(x: 0.20, y: 0.38, width: 0.12, height: 0.03)),
            RecognizedTextBox(text: "110101199205121234", rectNorm: CGRect(x: 0.20, y: 0.44, width: 0.18, height: 0.03)),
            // Text sitting directly on the clicked primary button (even if it looks like an email) -> MUST NOT be masked!
            RecognizedTextBox(text: "login@demo.io", rectNorm: CGRect(x: 0.71, y: 0.71, width: 0.10, height: 0.03))
        ]

        let regions = SensitiveDetector.detectRegions(
            from: ocrBoxes,
            targetRectNorm: clickedButtonRect,
            isSecureField: false
        )

        XCTAssertEqual(regions.count, 5, "All 5 surrounding sensitive items must be detected while excluding the clicked primary button")
        XCTAssertTrue(regions.allSatisfy(\.enabled))
        XCTAssertFalse(
            regions.contains(where: { $0.rect.intersects(clickedButtonRect) }),
            "Clicked primary button must NOT be accidentally masked"
        )
    }

    func testSecurePasswordFieldIsAlwaysMaskedEvenWhenClicked() {
        let passwordRect = CGRect(x: 0.35, y: 0.45, width: 0.24, height: 0.04)
        let regions = SensitiveDetector.detectRegions(
            from: [],
            targetRectNorm: passwordRect,
            isSecureField: true
        )

        XCTAssertEqual(regions.count, 1)
        XCTAssertEqual(regions[0].kind, .passwordField)
        XCTAssertEqual(regions[0].rect, passwordRect)
        XCTAssertTrue(regions[0].enabled)
    }
}
