import Foundation

/// How hues relate to one another within a generated palette.
public enum HarmonyMethod: String, CaseIterable, Codable, Sendable, Identifiable {
    case automatic
    case analogous
    case monochromatic
    case complementary
    case splitComplementary
    case triadic
    case tetradic
    case shades
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .automatic: "Smart"
        case .analogous: "Analogous"
        case .monochromatic: "Monochromatic"
        case .complementary: "Complementary"
        case .splitComplementary: "Split Complementary"
        case .triadic: "Triadic"
        case .tetradic: "Tetradic"
        case .shades: "Shades"
        case .custom: "Custom"
        }
    }

    public var summary: String {
        switch self {
        case .automatic: "Chooses a hue structure that suits the style and any locked colors."
        case .analogous: "Neighbouring hues within about 60° of each other."
        case .monochromatic: "One hue explored through lightness and chroma."
        case .complementary: "A hue and its opposite, with supporting tones."
        case .splitComplementary: "A hue and the two neighbours of its complement."
        case .triadic: "Three hues spaced roughly 120° apart."
        case .tetradic: "Two complementary pairs (rectangle or square)."
        case .shades: "A strict tonal ramp of a single hue."
        case .custom: "Your own anchor count and angular step."
        }
    }

    public var symbolName: String {
        switch self {
        case .automatic: "sparkles"
        case .analogous: "circle.lefthalf.filled"
        case .monochromatic: "circle.fill"
        case .complementary: "circle.righthalf.filled.inverse"
        case .splitComplementary: "triangle"
        case .triadic: "triangle.fill"
        case .tetradic: "square"
        case .shades: "square.stack.3d.down.forward"
        case .custom: "slider.horizontal.3"
        }
    }

    /// Methods a palette can be *classified* as (analysis never reports
    /// automatic or custom).
    public static let classifiable: [HarmonyMethod] = [
        .monochromatic, .analogous, .complementary, .splitComplementary, .triadic, .tetradic,
    ]
}

/// User-defined hue structure for `HarmonyMethod.custom`.
public struct CustomHarmony: Codable, Hashable, Sendable {
    /// Number of hue anchors, 1…6.
    public var anchorCount: Int
    /// Degrees between consecutive anchors.
    public var step: Double

    public init(anchorCount: Int = 3, step: Double = 72) {
        self.anchorCount = min(max(anchorCount, 1), 6)
        self.step = step
    }
}

/// A concrete hue structure: anchor offsets from a base hue plus how far
/// generated hues may wander from their anchor. Wheel angles are treated as
/// priors, not laws — `jitter` is the standard deviation of that wander.
public struct HueTemplate: Hashable, Sendable, Codable {
    public var name: String
    public var anchors: [Double]
    public var jitter: Double
    /// Colors form a lightness ramp (monochromatic/shades) rather than
    /// independent swatches.
    public var tonalRamp: Bool

    public init(name: String, anchors: [Double], jitter: Double, tonalRamp: Bool = false) {
        self.name = name
        self.anchors = anchors
        self.jitter = jitter
        self.tonalRamp = tonalRamp
    }

    /// Distance in degrees from `hue` to the nearest anchor when the template
    /// is rotated to `base`.
    public func distanceToNearestAnchor(hue: Double, base: Double) -> Double {
        anchors.map { ColorMath.hueDistance(hue, base + $0) }.min() ?? 180
    }

    public func nearestAnchorIndex(hue: Double, base: Double) -> Int {
        var best = 0
        var bestD = Double.infinity
        for (i, a) in anchors.enumerated() {
            let d = ColorMath.hueDistance(hue, base + a)
            if d < bestD { bestD = d; best = i }
        }
        return best
    }
}

extension HarmonyMethod {
    /// Templates that realise this method. Automatic draws from several.
    public func templates(custom: CustomHarmony, configuration: EngineConfiguration = .standard) -> [HueTemplate] {
        let j = configuration.templateJitter
        switch self {
        case .automatic:
            return [
                HueTemplate(name: "Analogous", anchors: [0, 32, -32], jitter: j.analogous),
                HueTemplate(name: "Accented analogous", anchors: [0, 30, -30, 180], jitter: j.analogous),
                HueTemplate(name: "Complementary", anchors: [0, 180], jitter: j.complementary),
                HueTemplate(name: "Split complementary", anchors: [0, 150, 210], jitter: j.split),
                HueTemplate(name: "Triadic", anchors: [0, 120, 240], jitter: j.triadic),
                HueTemplate(name: "Monochromatic", anchors: [0], jitter: j.monochromatic, tonalRamp: true),
            ]
        case .analogous:
            return [HueTemplate(name: "Analogous", anchors: [0, 30, -30], jitter: j.analogous)]
        case .monochromatic:
            return [HueTemplate(name: "Monochromatic", anchors: [0], jitter: j.monochromatic, tonalRamp: true)]
        case .complementary:
            return [HueTemplate(name: "Complementary", anchors: [0, 180], jitter: j.complementary)]
        case .splitComplementary:
            return [HueTemplate(name: "Split complementary", anchors: [0, 150, 210], jitter: j.split)]
        case .triadic:
            return [HueTemplate(name: "Triadic", anchors: [0, 120, 240], jitter: j.triadic)]
        case .tetradic:
            return [
                HueTemplate(name: "Tetradic rectangle", anchors: [0, 60, 180, 240], jitter: j.tetradic),
                HueTemplate(name: "Tetradic square", anchors: [0, 90, 180, 270], jitter: j.tetradic),
            ]
        case .shades:
            return [HueTemplate(name: "Shades", anchors: [0], jitter: j.shades, tonalRamp: true)]
        case .custom:
            let anchors = (0..<custom.anchorCount).map { Double($0) * custom.step }
            return [HueTemplate(name: "Custom", anchors: anchors, jitter: j.custom)]
        }
    }
}

/// Fits a hue template to a set of hues, returning the rotation (base hue)
/// that minimises the chroma-weighted squared distance to the nearest anchors.
/// Used both to honour multiple locked colors (best compromise rather than the
/// first lock winning) and to classify existing palettes.
public enum TemplateFitter {
    public struct Fit: Hashable, Sendable {
        public let base: Double
        /// Weighted RMS anchor distance in degrees.
        public let rmsDistance: Double
    }

    public static func fit(template: HueTemplate, hues: [Double], weights: [Double]) -> Fit? {
        guard !hues.isEmpty else { return nil }
        var candidates: [Double] = []
        for h in hues {
            for a in template.anchors { candidates.append(ColorMath.normalizeHue(h - a)) }
        }
        var best: Fit?
        for start in candidates {
            // A few fixed-point refinements: rotate the template by the
            // weighted mean residual until it settles.
            var base = start
            for _ in 0..<4 {
                var sx = 0.0, sy = 0.0
                for (i, h) in hues.enumerated() {
                    let idx = template.nearestAnchorIndex(hue: h, base: base)
                    let residual = ColorMath.signedHueDelta(from: base + template.anchors[idx], to: h)
                    sx += weights[i] * residual
                    sy += weights[i]
                }
                guard sy > 0 else { break }
                base = ColorMath.normalizeHue(base + sx / sy)
            }
            var cost = 0.0, total = 0.0
            for (i, h) in hues.enumerated() {
                let d = template.distanceToNearestAnchor(hue: h, base: base)
                cost += weights[i] * d * d
                total += weights[i]
            }
            let rms = total > 0 ? (cost / total).squareRoot() : 0
            if best == nil || rms < (best?.rmsDistance ?? .infinity) - 1e-9 {
                best = Fit(base: base, rmsDistance: rms)
            }
        }
        return best
    }
}
