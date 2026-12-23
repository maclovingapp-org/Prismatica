import Foundation

/// Style profiles adjust the engine's sampling envelopes and scoring
/// expectations. They are real constraints, not labels: see
/// `EngineConfiguration.envelope(for:)` for each profile's numbers.
public enum StyleProfile: String, CaseIterable, Codable, Sendable, Identifiable {
    case balanced
    case vivid
    case pastel
    case muted
    case dark
    case light
    case earthy
    case warm
    case cool
    case neon

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .balanced: "Balanced"
        case .vivid: "Vivid"
        case .pastel: "Pastel"
        case .muted: "Muted"
        case .dark: "Dark"
        case .light: "Light"
        case .earthy: "Earthy"
        case .warm: "Warm"
        case .cool: "Cool"
        case .neon: "Neon"
        }
    }

    public var summary: String {
        switch self {
        case .balanced: "Full tonal range with one or two confident accents."
        case .vivid: "High chroma, mid lightness, energetic."
        case .pastel: "Light, soft, low-chroma tints."
        case .muted: "Desaturated, sophisticated, calm."
        case .dark: "Deep tones for dark interfaces and moody work."
        case .light: "Airy, high-lightness tones."
        case .earthy: "Clays, ochres, olives and woods."
        case .warm: "Reds, oranges and golds."
        case .cool: "Blues, teals and violets."
        case .neon: "Maximum chroma, often anchored by a near-black."
        }
    }
}

/// A preferred hue region, expressed as a center and half-width in OKLCH degrees.
public struct HueBias: Codable, Hashable, Sendable {
    public var center: Double
    public var halfWidth: Double
    /// Probability that a candidate's base hue is sampled inside the region.
    public var strength: Double

    public init(center: Double, halfWidth: Double, strength: Double) {
        self.center = center; self.halfWidth = halfWidth; self.strength = strength
    }

    public func contains(_ hue: Double, margin: Double = 0) -> Bool {
        ColorMath.hueDistance(hue, center) <= halfWidth + margin
    }
}

/// The sampling and scoring envelope for a style profile.
public struct StyleEnvelope: Codable, Hashable, Sendable {
    /// OKLCH lightness range for non-neutral swatches.
    public var lightness: ClosedRange<Double>
    /// Chroma as a fraction of the maximum in-gamut chroma at that L and h.
    public var chromaFraction: ClosedRange<Double>
    /// Optional absolute cap on OKLCH chroma (pastels and muted tones).
    public var maxAbsoluteChroma: Double?
    public var hueBias: HueBias?
    /// Probability that one free slot becomes an intentional tinted neutral.
    public var neutralSlotProbability: Double
    /// Probability that one free slot becomes a deep, low-chroma anchor.
    public var darkAnchorProbability: Double
    /// Fraction of swatches that may be "loud" (near-maximum chroma at
    /// mid lightness) before the aesthetic prior objects.
    public var loudTolerance: Double
    /// Target chroma-weighted warmth in −1…1 (nil = no preference).
    public var temperatureTarget: Double?
    /// Scales the accidental-near-neutral and muddiness penalties; muted and
    /// earthy palettes legitimately live near those zones.
    public var mudTolerance: Double
    /// 0…1: how strongly sampled lightness is pulled toward each hue's
    /// maximum-chroma lightness (the gamut cusp). Vivid and neon use it so
    /// every hue reaches its most saturated form.
    public var cuspAttraction: Double = 0
}

/// All tunable numbers used by the generator, in one documented place.
public struct EngineConfiguration: Codable, Hashable, Sendable {
    public struct TemplateJitter: Codable, Hashable, Sendable {
        public var analogous = 9.0
        public var monochromatic = 4.0
        public var complementary = 12.0
        public var split = 10.0
        public var triadic = 10.0
        public var tetradic = 9.0
        public var shades = 1.5
        public var custom = 8.0
    }

    /// Relative weights of each scoring term. The total score is the weighted
    /// mean of the per-term scores (each 0…1, 1 = ideal). Terms that do not
    /// apply to a request (e.g. semantic constraints without roles) drop out
    /// of both numerator and denominator.
    public struct Weights: Codable, Hashable, Sendable {
        /// Hues sit near the selected template's anchors.
        public var harmony = 1.0
        /// Minimum and typical pairwise ΔEOK separation.
        public var separation = 1.4
        /// Lightness spread matches the contrast/drama preference with even steps.
        public var lightnessRhythm = 1.2
        /// Chroma level fits the profile with some variety.
        public var chromaBalance = 0.8
        /// Chroma-weighted warmth matches the temperature preference.
        public var temperature = 0.6
        /// Swatches stay within the profile's L/C/hue envelope.
        public var profileFit = 0.8
        /// Near-duplicate pairs (ΔEOK < duplicateThreshold).
        public var duplicates = 2.0
        /// Edge-of-gamut fragility and destructive sRGB mapping of P3 colors.
        public var gamutFragility = 0.4
        /// Distance from recently generated palettes.
        public var novelty = 0.8
        /// Known failure shapes: equally loud, muddy mids, accidental neutrals, outliers.
        public var aesthetic = 1.0
        /// Semantic role constraints (contrast, distinctness, status hues).
        public var semantic = 3.0
    }

    public var weights = Weights()
    public var templateJitter = TemplateJitter()

    /// Candidate pool: `basePool + perColorPool × size`, capped at `maxPool`.
    public var basePool = 140
    public var perColorPool = 24
    public var maxPool = 420
    /// Best candidates refined by annealing, and steps per refinement chain.
    public var refinementChains = 5
    public var baseRefinementSteps = 50
    public var perColorRefinementSteps = 10
    /// Annealing temperature (score units), decayed linearly to `finalTemperature`.
    public var initialTemperature = 0.02
    public var finalTemperature = 0.001

    /// ΔEOK below which two swatches count as near duplicates.
    public var duplicateThreshold = 0.04
    /// ΔEOK below which tonal-ramp neighbours count as duplicates.
    public var tonalDuplicateThreshold = 0.028
    /// Chroma band that reads as neither neutral nor colored.
    public var accidentalNeutralBand: ClosedRange<Double> = 0.022...0.042
    /// Lightness spread targets across the contrast/drama slider.
    public var minimumLightnessSpread = 0.22
    public var maximumLightnessSpread = 0.8
    /// Palette-level novelty: ΔEOK distance to recent palettes that counts as fresh.
    public var noveltyDistance: ClosedRange<Double> = 0.02...0.09

    public static let standard = EngineConfiguration()

    public init() {}

    // MARK: Style envelopes

    public func envelope(for style: StyleProfile) -> StyleEnvelope {
        var envelope = baseEnvelope(for: style)
        switch style {
        case .neon: envelope.cuspAttraction = 0.75
        case .vivid: envelope.cuspAttraction = 0.35
        default: break
        }
        return envelope
    }

    private func baseEnvelope(for style: StyleProfile) -> StyleEnvelope {
        switch style {
        case .balanced:
            StyleEnvelope(lightness: 0.28...0.94, chromaFraction: 0.32...0.86, maxAbsoluteChroma: nil, hueBias: nil,
                          neutralSlotProbability: 0.35, darkAnchorProbability: 0.2, loudTolerance: 0.4,
                          temperatureTarget: nil, mudTolerance: 0.6)
        case .vivid:
            StyleEnvelope(lightness: 0.45...0.86, chromaFraction: 0.72...1.0, maxAbsoluteChroma: nil, hueBias: nil,
                          neutralSlotProbability: 0.1, darkAnchorProbability: 0.15, loudTolerance: 0.8,
                          temperatureTarget: nil, mudTolerance: 1)
        case .pastel:
            StyleEnvelope(lightness: 0.82...0.95, chromaFraction: 0.28...0.7, maxAbsoluteChroma: 0.11, hueBias: nil,
                          neutralSlotProbability: 0.15, darkAnchorProbability: 0, loudTolerance: 1,
                          temperatureTarget: nil, mudTolerance: 0.7)
        case .muted:
            StyleEnvelope(lightness: 0.32...0.84, chromaFraction: 0.12...0.42, maxAbsoluteChroma: 0.1, hueBias: nil,
                          neutralSlotProbability: 0.35, darkAnchorProbability: 0.2, loudTolerance: 1,
                          temperatureTarget: nil, mudTolerance: 0.25)
        case .dark:
            StyleEnvelope(lightness: 0.13...0.52, chromaFraction: 0.35...0.88, maxAbsoluteChroma: nil, hueBias: nil,
                          neutralSlotProbability: 0.3, darkAnchorProbability: 0.3, loudTolerance: 0.6,
                          temperatureTarget: nil, mudTolerance: 0.6)
        case .light:
            StyleEnvelope(lightness: 0.78...0.97, chromaFraction: 0.16...0.62, maxAbsoluteChroma: 0.14, hueBias: nil,
                          neutralSlotProbability: 0.35, darkAnchorProbability: 0, loudTolerance: 1,
                          temperatureTarget: nil, mudTolerance: 0.7)
        case .earthy:
            StyleEnvelope(lightness: 0.28...0.8, chromaFraction: 0.26...0.62, maxAbsoluteChroma: 0.14,
                          hueBias: HueBias(center: 72, halfWidth: 72, strength: 0.85),
                          neutralSlotProbability: 0.35, darkAnchorProbability: 0.25, loudTolerance: 0.3,
                          temperatureTarget: 0.45, mudTolerance: 0.3)
        case .warm:
            StyleEnvelope(lightness: 0.35...0.9, chromaFraction: 0.45...0.95, maxAbsoluteChroma: nil,
                          hueBias: HueBias(center: 52, halfWidth: 62, strength: 0.9),
                          neutralSlotProbability: 0.25, darkAnchorProbability: 0.2, loudTolerance: 0.5,
                          temperatureTarget: 0.8, mudTolerance: 0.7)
        case .cool:
            StyleEnvelope(lightness: 0.3...0.9, chromaFraction: 0.4...0.92, maxAbsoluteChroma: nil,
                          hueBias: HueBias(center: 228, halfWidth: 68, strength: 0.9),
                          neutralSlotProbability: 0.25, darkAnchorProbability: 0.2, loudTolerance: 0.5,
                          temperatureTarget: -0.8, mudTolerance: 0.7)
        case .neon:
            StyleEnvelope(lightness: 0.62...0.9, chromaFraction: 0.9...1.0, maxAbsoluteChroma: nil, hueBias: nil,
                          neutralSlotProbability: 0, darkAnchorProbability: 0.65, loudTolerance: 1,
                          temperatureTarget: nil, mudTolerance: 1)
        }
    }

    /// Automatic-mode template preferences per style (indices follow
    /// `HarmonyMethod.automatic.templates`: analogous, accented analogous,
    /// complementary, split, triadic, monochromatic).
    public func automaticTemplateWeights(for style: StyleProfile) -> [Double] {
        switch style {
        case .balanced: [1.0, 1.1, 0.9, 0.8, 0.5, 0.35]
        case .vivid, .neon: [0.6, 0.9, 1.0, 1.0, 0.9, 0.15]
        case .pastel, .light: [1.0, 0.8, 0.7, 0.8, 0.7, 0.4]
        case .muted, .earthy: [1.2, 1.0, 0.6, 0.5, 0.3, 0.5]
        case .dark: [1.0, 1.0, 0.8, 0.6, 0.4, 0.5]
        case .warm, .cool: [1.4, 0.9, 0.4, 0.4, 0.2, 0.5]
        }
    }
}

/// OKLCH "warmth" of a hue: +1 near orange (≈ 55°), −1 near blue (≈ 235°).
public enum Temperature {
    public static func warmth(hue: Double) -> Double {
        cos((hue - 55) * .pi / 180)
    }

    /// Chroma-weighted mean warmth of a set of colors; neutrals carry no weight.
    public static func paletteWarmth(_ colors: [OKLCH]) -> Double {
        var sum = 0.0, weight = 0.0
        for c in colors where !c.isNearNeutral {
            let w = min(c.c, 0.2)
            sum += warmth(hue: c.h) * w
            weight += w
        }
        return weight > 0 ? sum / weight : 0
    }
}
