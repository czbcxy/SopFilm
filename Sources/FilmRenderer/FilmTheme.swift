import CoreGraphics
import Foundation
import FramingCore

/// Resolved RGBA color tuple for deterministic CoreGraphics rendering.
public struct RGBAColor: Equatable, Sendable {
    public let r: CGFloat
    public let g: CGFloat
    public let b: CGFloat
    public let a: CGFloat

    public init(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    public var cgColor: CGColor {
        CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [r, g, b, a])!
    }

    public var cssHex: String {
        let ri = Int((min(max(r, 0), 1) * 255).rounded())
        let gi = Int((min(max(g, 0), 1) * 255).rounded())
        let bi = Int((min(max(b, 0), 1) * 255).rounded())
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }

    public func withAlpha(_ alpha: CGFloat) -> RGBAColor {
        RGBAColor(r, g, b, alpha)
    }
}

/// Complete visual styling specification for a SopFilm poster theme.
public struct FilmThemePalette: Sendable {
    public let id: FilmThemeID
    public let isDark: Bool
    public let backgroundTop: RGBAColor
    public let backgroundBottom: RGBAColor
    public let accent: RGBAColor
    public let accentGlow: RGBAColor
    public let primaryText: RGBAColor
    public let secondaryText: RGBAColor
    public let slateBackground: RGBAColor
    public let slateBorder: RGBAColor
    public let viewportInnerHighlight: RGBAColor
    public let viewportShadow: RGBAColor
    public let pillBackground: RGBAColor
    public let pillText: RGBAColor
    public let letterboxBackdrop: RGBAColor
    public let letterboxDot: RGBAColor
    public let hasSprocketHoles: Bool
    public let grainOpacity: CGFloat
    public let minimapBackdrop: RGBAColor
    public let minimapBorder: RGBAColor

    public static func palette(for id: FilmThemeID) -> FilmThemePalette {
        switch id {
        case .darkroomSilver:
            return FilmThemePalette(
                id: .darkroomSilver,
                isDark: true,
                backgroundTop: RGBAColor(0.082, 0.086, 0.102, 1.0),
                backgroundBottom: RGBAColor(0.118, 0.122, 0.145, 1.0),
                accent: RGBAColor(0.961, 0.620, 0.043, 1.0),       // Warm amber #F59E0B
                accentGlow: RGBAColor(0.961, 0.620, 0.043, 0.45),
                primaryText: RGBAColor(0.957, 0.957, 0.961, 1.0),
                secondaryText: RGBAColor(0.650, 0.665, 0.710, 1.0),
                slateBackground: RGBAColor(0.125, 0.130, 0.155, 0.92),
                slateBorder: RGBAColor(1.0, 1.0, 1.0, 0.10),
                viewportInnerHighlight: RGBAColor(1.0, 1.0, 1.0, 0.22),
                viewportShadow: RGBAColor(0.0, 0.0, 0.0, 0.55),
                pillBackground: RGBAColor(0.961, 0.620, 0.043, 0.18),
                pillText: RGBAColor(0.988, 0.827, 0.302, 1.0),
                letterboxBackdrop: RGBAColor(0.14, 0.15, 0.18, 1.0),
                letterboxDot: RGBAColor(1.0, 1.0, 1.0, 0.07),
                hasSprocketHoles: true,
                grainOpacity: 0.065,
                minimapBackdrop: RGBAColor(0.09, 0.10, 0.13, 0.86),
                minimapBorder: RGBAColor(1.0, 1.0, 1.0, 0.24)
            )

        case .fujiWarmWhite:
            return FilmThemePalette(
                id: .fujiWarmWhite,
                isDark: false,
                backgroundTop: RGBAColor(0.969, 0.953, 0.922, 1.0), // Warm archival #F7F3EB
                backgroundBottom: RGBAColor(0.937, 0.910, 0.855, 1.0),
                accent: RGBAColor(0.059, 0.463, 0.431, 1.0),        // Deep Fuji teal #0F766E
                accentGlow: RGBAColor(0.059, 0.463, 0.431, 0.35),
                primaryText: RGBAColor(0.122, 0.141, 0.129, 1.0),
                secondaryText: RGBAColor(0.412, 0.427, 0.400, 1.0),
                slateBackground: RGBAColor(0.992, 0.984, 0.968, 0.95),
                slateBorder: RGBAColor(0.122, 0.141, 0.129, 0.10),
                viewportInnerHighlight: RGBAColor(1.0, 1.0, 1.0, 0.65),
                viewportShadow: RGBAColor(0.24, 0.20, 0.14, 0.20),
                pillBackground: RGBAColor(0.059, 0.463, 0.431, 0.12),
                pillText: RGBAColor(0.059, 0.463, 0.431, 1.0),
                letterboxBackdrop: RGBAColor(0.91, 0.88, 0.83, 1.0),
                letterboxDot: RGBAColor(0.18, 0.16, 0.12, 0.08),
                hasSprocketHoles: false,
                grainOpacity: 0.055,
                minimapBackdrop: RGBAColor(0.98, 0.97, 0.94, 0.90),
                minimapBorder: RGBAColor(0.059, 0.463, 0.431, 0.32)
            )

        case .auroraStudio:
            return FilmThemePalette(
                id: .auroraStudio,
                isDark: true,
                backgroundTop: RGBAColor(0.067, 0.086, 0.192, 1.0), // Indigo #111631
                backgroundBottom: RGBAColor(0.145, 0.102, 0.294, 1.0), // Violet #251A4B
                accent: RGBAColor(0.220, 0.741, 0.973, 1.0),        // Bright cyan #38BDF8
                accentGlow: RGBAColor(0.220, 0.741, 0.973, 0.50),
                primaryText: RGBAColor(0.965, 0.980, 1.0, 1.0),
                secondaryText: RGBAColor(0.675, 0.745, 0.875, 1.0),
                slateBackground: RGBAColor(0.102, 0.122, 0.255, 0.86),
                slateBorder: RGBAColor(0.220, 0.741, 0.973, 0.24),
                viewportInnerHighlight: RGBAColor(0.65, 0.88, 1.0, 0.30),
                viewportShadow: RGBAColor(0.02, 0.03, 0.10, 0.58),
                pillBackground: RGBAColor(0.220, 0.741, 0.973, 0.18),
                pillText: RGBAColor(0.490, 0.855, 0.992, 1.0),
                letterboxBackdrop: RGBAColor(0.11, 0.13, 0.26, 1.0),
                letterboxDot: RGBAColor(0.55, 0.82, 1.0, 0.10),
                hasSprocketHoles: false,
                grainOpacity: 0.045,
                minimapBackdrop: RGBAColor(0.08, 0.10, 0.22, 0.88),
                minimapBorder: RGBAColor(0.220, 0.741, 0.973, 0.42)
            )

        case .minimalDocWhite:
            return FilmThemePalette(
                id: .minimalDocWhite,
                isDark: false,
                backgroundTop: RGBAColor(0.976, 0.980, 0.988, 1.0), // Crisp #F9FAFC
                backgroundBottom: RGBAColor(0.945, 0.953, 0.969, 1.0),
                accent: RGBAColor(0.067, 0.094, 0.153, 1.0),        // Ink black #111827
                accentGlow: RGBAColor(0.145, 0.388, 0.922, 0.28),
                primaryText: RGBAColor(0.067, 0.094, 0.153, 1.0),
                secondaryText: RGBAColor(0.392, 0.455, 0.545, 1.0),
                slateBackground: RGBAColor(1.0, 1.0, 1.0, 0.98),
                slateBorder: RGBAColor(0.067, 0.094, 0.153, 0.14),
                viewportInnerHighlight: RGBAColor(0.067, 0.094, 0.153, 0.16),
                viewportShadow: RGBAColor(0.067, 0.094, 0.153, 0.14),
                pillBackground: RGBAColor(0.067, 0.094, 0.153, 0.08),
                pillText: RGBAColor(0.067, 0.094, 0.153, 1.0),
                letterboxBackdrop: RGBAColor(0.93, 0.94, 0.96, 1.0),
                letterboxDot: RGBAColor(0.07, 0.09, 0.15, 0.07),
                hasSprocketHoles: false,
                grainOpacity: 0.025,
                minimapBackdrop: RGBAColor(1.0, 1.0, 1.0, 0.94),
                minimapBorder: RGBAColor(0.067, 0.094, 0.153, 0.30)
            )
        }
    }

    /// Deterministic cached monochrome grain tile (`128×128`) for subtle film texture.
    public static let grainTileImage: CGImage = {
        let size = 128
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        var state: UInt64 = 0x5EED_F11A_9021_7731

        for i in 0..<(size * size) {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let val = UInt8((state >> 56) & 0xFF)
            let base = i * 4
            pixels[base] = val
            pixels[base + 1] = val
            pixels[base + 2] = val
            pixels[base + 3] = 255
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        return CGImage(
            width: size,
            height: size,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: size * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )!
    }()
}
