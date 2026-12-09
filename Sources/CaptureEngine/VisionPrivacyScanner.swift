import CoreGraphics
import Foundation
import FramingCore
import Vision

/// 100% on-device Vision OCR privacy scanner.
/// Runs `VNRecognizeTextRequest` (Chinese + English) locally on `framePre` and pipes results
/// through `SensitiveDetector` to emit default-enabled frosted-glass privacy regions.
public enum VisionPrivacyScanner {

    /// Performs on-device OCR on `image` and detects sensitive credentials/PII regions.
    /// Automatically excludes the clicked primary button text unless `isSecureField == true`.
    public static func scan(
        image: CGImage,
        targetRectNorm: CGRect,
        isSecureField: Bool,
        secureFieldRectsNorm: [CGRect] = []
    ) -> [SensitiveRegion] {
        let recognizedBoxes = recognizeText(in: image)
        return SensitiveDetector.detectRegions(
            from: recognizedBoxes,
            targetRectNorm: targetRectNorm,
            isSecureField: isSecureField,
            secureFieldRectsNorm: secureFieldRectsNorm
        )
    }

    /// Runs `VNRecognizeTextRequest` locally and converts bounding boxes from Vision's
    /// bottom-left coordinate system into unified top-left `[0, 1]` coordinates.
    public static func recognizeText(in image: CGImage) -> [RecognizedTextBox] {
        var boxes: [RecognizedTextBox] = []

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        // Preserve literal keys/tokens (e.g., sk-..., ghp_..., AKIA...) without dictionary auto-correction.
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.008

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
            if let observations = request.results {
                boxes.reserveCapacity(observations.count)
                for obs in observations {
                    guard let candidate = obs.topCandidates(1).first else { continue }
                    let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { continue }
                    let topLeftRect = CoordinateNormalizer.visionBottomLeftToTopLeft(obs.boundingBox)
                    boxes.append(RecognizedTextBox(text: text, rectNorm: topLeftRect))
                }
            }
        } catch {
            // Vision OCR errors degrade gracefully to secure-field-only masking.
        }

        return boxes
    }
}
