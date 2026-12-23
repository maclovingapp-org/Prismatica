import Foundation

/// WCAG 2.2 contrast (https://www.w3.org/TR/WCAG22/#dfn-contrast-ratio).
///
/// Relative luminance is computed from gamut-mapped sRGB with the sRGB
/// transfer function, as WCAG specifies. Colors with alpha are first
/// composited over their backdrop in linear light.
public enum Contrast {
    public enum Threshold: String, CaseIterable, Codable, Sendable, Identifiable {
        /// 3:1 — large text (AA) and graphical objects / UI components (1.4.11).
        case aaLarge
        /// 4.5:1 — normal text (AA), large text (AAA).
        case aaNormal
        /// 7:1 — normal text (AAA).
        case aaa

        public var id: String { rawValue }

        public var ratio: Double {
            switch self {
            case .aaLarge: 3
            case .aaNormal: 4.5
            case .aaa: 7
            }
        }

        public var shortLabel: String {
            switch self {
            case .aaLarge: "AA Large"
            case .aaNormal: "AA"
            case .aaa: "AAA"
            }
        }

        public var explanation: String {
            switch self {
            case .aaLarge: "3:1 — large text (18pt, or 14pt bold) and UI components/graphics"
            case .aaNormal: "4.5:1 — body text at WCAG AA"
            case .aaa: "7:1 — body text at WCAG AAA"
            }
        }
    }

    /// The outcome of checking a pair against every WCAG threshold.
    public struct Report: Hashable, Sendable {
        public let ratio: Double
        public init(ratio: Double) { self.ratio = ratio }
        public var passesAANormal: Bool { ratio >= 4.5 }
        public var passesAALarge: Bool { ratio >= 3 }
        public var passesAAA: Bool { ratio >= 7 }
        public var passesAAALarge: Bool { ratio >= 4.5 }
        public var passesUIComponents: Bool { ratio >= 3 }

        public func passes(_ threshold: Threshold) -> Bool { ratio >= threshold.ratio }

        /// The strictest level passed, for compact badges.
        public var badge: String {
            if passesAAA { return "AAA" }
            if passesAANormal { return "AA" }
            if passesAALarge { return "AA Large" }
            return "Fail"
        }
    }

    /// WCAG relative luminance, 0…1.
    public static func relativeLuminance(_ color: ColorValue) -> Double {
        let rgb = color.srgbMappedRGB
        // WCAG 2.2 uses the 0.04045 threshold (corrected from 0.03928 in 2.0).
        let r = ColorMath.decodeSRGB(rgb.r), g = ColorMath.decodeSRGB(rgb.g), b = ColorMath.decodeSRGB(rgb.b)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    /// Alpha-composites `foreground` over an opaque `background` in linear light.
    public static func composite(_ foreground: ColorValue, over background: ColorValue) -> ColorValue {
        if foreground.alpha >= 1 { return foreground }
        let a = foreground.alpha
        let fg = foreground.linearRGB(in: .displayP3)
        let bg = background.linearRGB(in: .displayP3)
        let out = (fg.0 * a + bg.0 * (1 - a), fg.1 * a + bg.1 * (1 - a), fg.2 * a + bg.2 * (1 - a))
        return ColorValue(linearRGB: out, space: .displayP3, alpha: 1)
    }

    public static func ratio(_ a: ColorValue, _ b: ColorValue) -> Double {
        let opaqueB = b.alpha < 1 ? composite(b, over: .white) : b
        let opaqueA = composite(a, over: opaqueB)
        let la = relativeLuminance(opaqueA), lb = relativeLuminance(opaqueB)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    public static func report(_ foreground: ColorValue, on background: ColorValue) -> Report {
        Report(ratio: ratio(foreground, background))
    }

    // MARK: - Foreground selection

    public static let nearBlack = ColorValue(r8: 0x16, g8: 0x16, b8: 0x1A)
    public static let nearWhite = ColorValue(r8: 0xFB, g8: 0xFB, b8: 0xFD)

    /// Picks black, white, near-black or near-white for text and icons drawn on
    /// `background`. Softer near-black/near-white tones are preferred when they
    /// still reach `minimumRatio`; otherwise the pure extreme on the better
    /// side is used.
    public static func bestForeground(on background: ColorValue, minimumRatio: Double = 4.5) -> ColorValue {
        let opaque = background.alpha < 1 ? composite(background, over: .white) : background
        let darkRatio = ratio(nearBlack, opaque)
        let lightRatio = ratio(nearWhite, opaque)
        let preferDark = darkRatio >= lightRatio
        let soft = preferDark ? nearBlack : nearWhite
        if max(darkRatio, lightRatio) >= minimumRatio { return soft }
        // Compare the pure extremes themselves: near luminance ≈ 0.19 the soft
        // tones favor white while only black reaches the minimum.
        return ratio(.black, opaque) >= ratio(.white, opaque) ? .black : .white
    }

    // MARK: - Nearest compliant adjustment

    public struct Adjustment: Hashable, Sendable {
        public let color: ColorValue
        public let ratio: Double
        /// ΔEOK between the original and the adjusted color.
        public let distance: Double
    }

    /// Finds the perceptually closest color to `color` that reaches
    /// `targetRatio` against `other`, by moving OKLCH lightness up or down
    /// (hue preserved; chroma reduced only when the gamut requires it).
    /// Returns nil when neither direction can reach the target.
    public static func nearestCompliant(adjusting color: ColorValue, against other: ColorValue,
                                        targetRatio: Double, space: RGBSpace = .sRGB) -> Adjustment? {
        let current = ratio(color, other)
        if current >= targetRatio {
            return Adjustment(color: color, ratio: current, distance: 0)
        }
        let lch = color.oklch
        var best: Adjustment?
        for towardLight in [true, false] {
            let extreme = towardLight ? 1.0 : 0.0
            let extremeColor = candidate(lch: lch, l: extreme, alpha: color.alpha, space: space)
            guard ratio(extremeColor, other) >= targetRatio else { continue }
            // Contrast is monotonic in L on each side of the other color's
            // luminance, so a bisection between current L and the extreme is exact.
            var passing = extreme
            var failing = lch.l
            for _ in 0..<32 {
                let mid = (passing + failing) / 2
                let c = candidate(lch: lch, l: mid, alpha: color.alpha, space: space)
                if ratio(c, other) >= targetRatio { passing = mid } else { failing = mid }
            }
            let result = candidate(lch: lch, l: passing, alpha: color.alpha, space: space)
            let adjustment = Adjustment(color: result, ratio: ratio(result, other), distance: result.distance(to: color))
            if let existing = best, existing.distance <= adjustment.distance { continue }
            best = adjustment
        }
        return best
    }

    private static func candidate(lch: OKLCH, l: Double, alpha: Double, space: RGBSpace) -> ColorValue {
        GamutMapper.strictlyReduceChroma(ColorValue(oklch: OKLCH(l: l, c: lch.c, h: lch.h), alpha: alpha), to: space)
    }
}
