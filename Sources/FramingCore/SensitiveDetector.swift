import CoreGraphics
import Foundation

/// A single text block recognized on-device (e.g., via Apple Vision `VNRecognizeTextRequest`),
/// using unified top-left `[0, 1]` coordinates relative to `framePre`.
public struct RecognizedTextBox: Equatable, Sendable {
    public var text: String
    public var rectNorm: CGRect

    public init(text: String, rectNorm: CGRect) {
        self.text = text
        self.rectNorm = rectNorm
    }
}

/// 100% on-device deterministic privacy & secret scanner.
/// Scans recognized text blocks for API keys, tokens, JWTs, emails, phone numbers,
/// national IDs, bank cards, internal `IP:Port`, and marks `AXSecureTextField` regions.
/// Automatically protects the clicked primary button text from false-positive masking.
public enum SensitiveDetector {

    private struct PatternRule: @unchecked Sendable {
        let kind: SensitiveKind
        let regex: NSRegularExpression
        let extraValidator: (@Sendable (String) -> Bool)?
    }

    private static let rules: [PatternRule] = {
        func make(_ kind: SensitiveKind, _ pattern: String, validator: (@Sendable (String) -> Bool)? = nil) -> PatternRule {
            let regex = try! NSRegularExpression(pattern: pattern, options: [])
            return PatternRule(kind: kind, regex: regex, extraValidator: validator)
        }

        return [
            // OpenAI / Anthropic / Stripe-style sk- keys
            make(.apiKey, #"(?<![A-Za-z0-9_-])sk-[A-Za-z0-9_-]{12,}(?![A-Za-z0-9_-])"#),
            // GitHub Personal Access Tokens (ghp_, gho_, ghu_, ghs_, github_pat_)
            make(.apiKey, #"(?<![A-Za-z0-9_])(?:gh[pous]_[A-Za-z0-9]{16,}|github_pat_[A-Za-z0-9_]{20,})(?![A-Za-z0-9_])"#),
            // AWS Access Key IDs
            make(.apiKey, #"(?<![A-Z0-9])AKIA[0-9A-Z]{16}(?![A-Z0-9])"#),
            // Bearer tokens
            make(.token, #"Bearer\s+[A-Za-z0-9._\-]{12,}"#),
            // JWTs (header.payload.signature)
            make(.token, #"(?<![A-Za-z0-9_-])eyJ[A-Za-z0-9_-]{6,}\.eyJ[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{6,}(?![A-Za-z0-9_-])"#),
            // Email addresses
            make(.email, #"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#),
            // Internal IPv4:Port (10.x, 172.16-31.x, 192.168.x, 127.0.0.1)
            make(.internalIP, #"(?<!\d)(?:10(?:\.\d{1,3}){3}|172\.(?:1[6-9]|2\d|3[01])(?:\.\d{1,3}){2}|192\.168(?:\.\d{1,3}){2}|127\.0\.0\.1):\d{2,5}(?!\d)"#),
            // Mainland China 18-digit ID Card
            make(.idCard, #"(?<!\d)[1-9]\d{5}(?:19|20)\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])\d{3}[\dXx](?!\d)"#),
            // Mainland China 11-digit mobile phone (plain or 3-4-4 separated)
            make(.phone, #"(?<!\d)1[3-9]\d(?:[\s\-]?\d{4}){2}(?!\d)"#),
            // Bank card numbers (16-19 digits, optionally space/hyphen grouped)
            make(.bankCard, #"(?<!\d)(?:\d{4}[\s\-]?){3}\d{4,7}(?!\d)"#, validator: { match in
                let digits = match.filter(\.isNumber)
                return digits.count >= 16 && digits.count <= 19
            })
        ]
    }()

    /// Classifies a single string and returns the highest-priority matched `SensitiveKind`, if any.
    public static func classifyText(_ text: String) -> (kind: SensitiveKind, matched: String)? {
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)

        for rule in rules {
            let matches = rule.regex.matches(in: text, options: [], range: fullRange)
            for match in matches {
                let matchedStr = nsText.substring(with: match.range)
                if let validator = rule.extraValidator, !validator(matchedStr) {
                    continue
                }
                return (rule.kind, matchedStr)
            }
        }
        return nil
    }

    /// Scans OCR text boxes and element security metadata to emit default-enabled `SensitiveRegion`s.
    /// Excludes any text box that overlaps strongly with the clicked primary target control (unless
    /// the target itself is a secure password field).
    public static func detectRegions(
        from textBoxes: [RecognizedTextBox],
        targetRectNorm: CGRect,
        isSecureField: Bool,
        secureFieldRectsNorm: [CGRect] = []
    ) -> [SensitiveRegion] {
        var regions: [SensitiveRegion] = []

        // 1. Always mask AXSecureTextField when clicked or reported.
        if isSecureField && targetRectNorm.width > 0 && targetRectNorm.height > 0 {
            regions.append(
                SensitiveRegion(
                    rect: targetRectNorm,
                    kind: .passwordField,
                    matchedPreview: "••••••••",
                    enabled: true
                )
            )
        }

        for secRect in secureFieldRectsNorm where secRect.width > 0 && secRect.height > 0 {
            if !regions.contains(where: { overlapRatio($0.rect, secRect) > 0.6 }) {
                regions.append(
                    SensitiveRegion(
                        rect: secRect,
                        kind: .passwordField,
                        matchedPreview: "••••••••",
                        enabled: true
                    )
                )
            }
        }

        // 2. Scan OCR text boxes against deterministic secret & PII rules.
        for box in textBoxes {
            guard let (kind, matched) = classifyText(box.text) else { continue }

            // Guard: Do NOT blur the text of the primary clicked button itself (when not a secure field).
            if !isSecureField && overlapsClickedTarget(box.rectNorm, targetRectNorm) {
                continue
            }

            // Slightly pad OCR tight box so frosted mask cleanly covers glyphs.
            let padded = padNormalizedRect(box.rectNorm, dx: 0.003, dy: 0.004)

            if !regions.contains(where: { overlapRatio($0.rect, padded) > 0.65 }) {
                regions.append(
                    SensitiveRegion(
                        rect: padded,
                        kind: kind,
                        matchedPreview: redactPreview(matched),
                        enabled: true
                    )
                )
            }
        }

        return regions
    }

    /// Returns true if an OCR text box strongly overlaps the clicked target control.
    public static func overlapsClickedTarget(_ ocrRect: CGRect, _ targetRect: CGRect) -> Bool {
        guard targetRect.width > 0, targetRect.height > 0, ocrRect.width > 0, ocrRect.height > 0 else {
            return false
        }
        let inter = ocrRect.intersection(targetRect)
        guard !inter.isNull, inter.width > 0, inter.height > 0 else { return false }

        let interArea = inter.width * inter.height
        let minArea = min(ocrRect.width * ocrRect.height, targetRect.width * targetRect.height)
        let containment = minArea > 0 ? (interArea / minArea) : 0
        let unionArea = ocrRect.width * ocrRect.height + targetRect.width * targetRect.height - interArea
        let iou = unionArea > 0 ? (interArea / unionArea) : 0

        return containment > 0.45 || iou > 0.35
    }

    private static func overlapRatio(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let inter = a.intersection(b)
        guard !inter.isNull else { return 0 }
        let interArea = inter.width * inter.height
        let minArea = min(a.width * a.height, b.width * b.height)
        return minArea > 0 ? interArea / minArea : 0
    }

    private static func padNormalizedRect(_ rect: CGRect, dx: CGFloat, dy: CGFloat) -> CGRect {
        let minX = max(0.0, rect.minX - dx)
        let minY = max(0.0, rect.minY - dy)
        let maxX = min(1.0, rect.maxX + dx)
        let maxY = min(1.0, rect.maxY + dy)
        return CGRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY))
    }

    private static func redactPreview(_ raw: String) -> String {
        guard raw.count > 6 else { return "••••" }
        let prefix = raw.prefix(3)
        let suffix = raw.suffix(2)
        return "\(prefix)•••\(suffix)"
    }
}
