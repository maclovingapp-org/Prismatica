import Foundation

/// Deterministic palette metrics and a plain-language explanation built only
/// from those metrics (no generative text).
public struct PaletteAnalysis: Hashable, Sendable {
    public struct HarmonyClassification: Hashable, Sendable {
        /// nil when the palette is mostly neutral.
        public var method: HarmonyMethod?
        public var label: String
        /// 0…1: how tightly hues sit on the template.
        public var confidence: Double
        public var baseHue: Double
        public var rmsDistance: Double
    }

    public struct Distribution: Hashable, Sendable {
        public var values: [Double]
        public var minimum: Double
        public var maximum: Double
        public var mean: Double
        public var standardDeviation: Double
        public var spread: Double { maximum - minimum }

        init(_ values: [Double]) {
            self.values = values
            minimum = values.min() ?? 0
            maximum = values.max() ?? 0
            mean = values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
            let m = mean
            standardDeviation = values.isEmpty ? 0 : (values.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(values.count)).squareRoot()
        }
    }

    public struct TemperatureBalance: Hashable, Sendable {
        public var warmth: Double
        public var warm: Int
        public var cool: Int
        public var neutral: Int
        public var label: String
    }

    public var harmony: HarmonyClassification
    public var temperature: TemperatureBalance
    public var lightness: Distribution
    public var chroma: Distribution
    public var minimumSeparation: Double
    public var closestPair: [Int]
    public var contrastMatrix: [[Double]]
    public var textReadyPairs: Int
    public var totalPairs: Int
    public var visionRobustness: ColorVisionRobustness.Result
    public var qualityScore: Double
    public var observations: [String]
}

public enum PaletteAnalyzer {
    public static func analyze(_ colors: [ColorValue], style: StyleProfile = .balanced) -> PaletteAnalysis {
        let lch = colors.map(\.oklch)
        let harmony = classify(lch)

        var warm = 0, cool = 0, neutral = 0
        for c in lch {
            if c.isNearNeutral { neutral += 1 } else if Temperature.warmth(hue: c.h) >= 0 { warm += 1 } else { cool += 1 }
        }
        let warmth = Temperature.paletteWarmth(lch)
        let tempLabel = abs(warmth) < 0.2 ? "Balanced temperature" : warmth > 0 ? (warmth > 0.6 ? "Warm" : "Warm-leaning") : (warmth < -0.6 ? "Cool" : "Cool-leaning")
        let temperature = PaletteAnalysis.TemperatureBalance(warmth: warmth, warm: warm, cool: cool, neutral: neutral, label: tempLabel)

        let lightness = PaletteAnalysis.Distribution(lch.map(\.l))
        let chroma = PaletteAnalysis.Distribution(lch.map(\.c))

        var minSep = Double.infinity
        var closest: [Int] = []
        var matrix = Array(repeating: Array(repeating: 1.0, count: colors.count), count: colors.count)
        var textReady = 0, pairs = 0
        for i in 0..<colors.count {
            for j in (i + 1)..<colors.count {
                let d = colors[i].distance(to: colors[j])
                if d < minSep { minSep = d; closest = [i, j] }
                let r = Contrast.ratio(colors[i], colors[j])
                matrix[i][j] = r
                matrix[j][i] = r
                pairs += 1
                if r >= 4.5 { textReady += 1 }
            }
        }
        if minSep == .infinity { minSep = 0 }

        let vision = ColorVisionRobustness.evaluate(colors)
        let template = harmony.method.flatMap { $0.templates(custom: CustomHarmony()).first }
            ?? HueTemplate(name: "Free", anchors: [0], jitter: 30)
        let scorer = PaletteScorer(context: PaletteScorer.context(for: style))
        let quality = colors.count > 1 ? scorer.total(colors, template: template, base: harmony.baseHue) : 0

        var notes: [String] = []
        if let method = harmony.method {
            notes.append(String(format: "Reads as %@ around %.0f° (hues within ±%.0f° of the template).",
                                method.displayName.lowercased(), harmony.baseHue, harmony.rmsDistance))
        } else {
            notes.append("Mostly neutral: fewer than two swatches carry noticeable chroma.")
        }
        notes.append("\(tempLabel): \(warm) warm, \(cool) cool, \(neutral) neutral.")
        if colors.count > 1 {
            if lightness.spread >= 0.55 {
                notes.append(String(format: "Lightness spans %.2f–%.2f, giving a clear tonal hierarchy for backgrounds and text.", lightness.minimum, lightness.maximum))
            } else if lightness.spread < 0.25 {
                notes.append(String(format: "Lightness is compressed (spread %.2f); add a much lighter or darker swatch for readable text.", lightness.spread))
            } else {
                notes.append(String(format: "Moderate lightness spread (%.2f).", lightness.spread))
            }
        }
        let loud = lch.filter { $0.c > 0.17 }.count
        if chroma.mean < 0.04 {
            notes.append(String(format: "Restrained chroma (mean %.3f) — calm, but accents may need more punch.", chroma.mean))
        } else if loud >= 4 && Double(loud) / Double(max(1, colors.count)) > 0.6 {
            notes.append("Most swatches are near full chroma; they will compete for attention.")
        } else {
            notes.append(String(format: "Chroma ranges %.3f–%.3f.", chroma.minimum, chroma.maximum))
        }
        if closest.count == 2 {
            if minSep < 0.04 {
                notes.append(String(format: "Swatches %d and %d are nearly identical (ΔEOK %.3f).", closest[0] + 1, closest[1] + 1, minSep))
            } else if minSep < 0.08 {
                notes.append(String(format: "Closest pair is %d and %d (ΔEOK %.3f); fine for tonal steps, risky for distinct meanings.", closest[0] + 1, closest[1] + 1, minSep))
            }
        }
        if pairs > 0 {
            notes.append("\(textReady) of \(pairs) pairs reach 4.5:1 for body text.")
        }
        if let worst = vision.confusedPairs.first {
            notes.append(String(format: "Color-vision robustness %.0f/100; %@ brings %d and %d close together.",
                                vision.score, worst.deficiency.displayName.lowercased(), worst.first + 1, worst.second + 1))
        } else if colors.count > 1 {
            notes.append(String(format: "Color-vision robustness %.0f/100; no pair collapses under the simulations.", vision.score))
        }

        return PaletteAnalysis(harmony: harmony, temperature: temperature, lightness: lightness, chroma: chroma,
                               minimumSeparation: minSep, closestPair: closest, contrastMatrix: matrix,
                               textReadyPairs: textReady, totalPairs: pairs, visionRobustness: vision,
                               qualityScore: quality, observations: notes)
    }

    /// Picks the harmony template that best explains the chromatic hues,
    /// preferring simpler templates when fits are close.
    public static func classify(_ lch: [OKLCH]) -> PaletteAnalysis.HarmonyClassification {
        let chromatic = lch.filter { !$0.isNearNeutral }
        guard chromatic.count >= 2 else {
            let base = chromatic.first?.h ?? 0
            if chromatic.count == 1 {
                return .init(method: .monochromatic, label: "Monochromatic", confidence: 0.6, baseHue: base, rmsDistance: 0)
            }
            return .init(method: nil, label: "Neutral", confidence: 1, baseHue: 0, rmsDistance: 0)
        }
        let hues = chromatic.map(\.h)
        let weights = chromatic.map { 0.3 + min($0.c, 0.25) * 4 }
        // Complexity penalty in degrees: a more complex template must fit
        // noticeably better to be chosen.
        let complexity: [HarmonyMethod: Double] = [
            .monochromatic: 0, .analogous: 3, .complementary: 5, .splitComplementary: 7, .triadic: 8, .tetradic: 10,
        ]
        var best: (HarmonyMethod, TemplateFitter.Fit, Double)?
        for method in HarmonyMethod.classifiable {
            for template in method.templates(custom: CustomHarmony()) {
                guard let fit = TemplateFitter.fit(template: template, hues: hues, weights: weights) else { continue }
                // Anchors must actually be used for multi-anchor templates.
                let used = Set(hues.map { template.nearestAnchorIndex(hue: $0, base: fit.base) })
                let coveragePenalty = Double(max(0, min(template.anchors.count, hues.count) - used.count)) * 12
                let cost = fit.rmsDistance + (complexity[method] ?? 0) + coveragePenalty
                if best == nil || cost < (best?.2 ?? .infinity) { best = (method, fit, cost) }
            }
        }
        guard let (method, fit, _) = best else {
            return .init(method: nil, label: "Free-form", confidence: 0, baseHue: 0, rmsDistance: 0)
        }
        let confidence = exp(-pow(fit.rmsDistance / 18, 2))
        let label = confidence < 0.35 ? "Free-form (closest: \(method.displayName))" : method.displayName
        return .init(method: method, label: label, confidence: confidence, baseHue: fit.base, rmsDistance: fit.rmsDistance)
    }
}

/// Perceptual palette-to-palette distance: symmetric mean nearest-neighbour
/// ΔEOK (a Chamfer distance), insensitive to swatch order and palette size.
public enum PaletteSimilarity {
    public static func distance(_ a: [ColorValue], _ b: [ColorValue]) -> Double {
        guard !a.isEmpty, !b.isEmpty else { return .infinity }
        func directed(_ x: [ColorValue], _ y: [ColorValue]) -> Double {
            x.map { c in y.map { c.distance(to: $0) }.min() ?? 0 }.reduce(0, +) / Double(x.count)
        }
        return (directed(a, b) + directed(b, a)) / 2
    }

    /// Hue families present in a palette, for library filtering.
    public static func hueFamilies(_ colors: [ColorValue]) -> Set<HueFamily> {
        Set(colors.map { HueFamily.classify($0) })
    }
}

/// Coarse hue buckets for filtering and search.
public enum HueFamily: String, CaseIterable, Codable, Sendable, Identifiable {
    case red, orange, yellow, green, teal, blue, purple, pink, neutral

    public var id: String { rawValue }

    public var displayName: String { rawValue.capitalized }

    /// OKLCH hue centers (degrees) chosen from the sRGB primaries/secondaries.
    public static func classify(_ color: ColorValue) -> HueFamily {
        let lch = color.oklch
        if lch.c < 0.035 { return .neutral }
        switch lch.h {
        case 0..<15, 345..<360: return .pink
        case 15..<45: return .red
        case 45..<80: return .orange
        case 80..<118: return .yellow
        case 118..<165: return .green
        case 165..<215: return .teal
        case 215..<280: return .blue
        case 280..<320: return .purple
        default: return .pink
        }
    }

    public var representative: ColorValue {
        switch self {
        case .red: ColorValue(oklch: OKLCH(l: 0.6, c: 0.2, h: 28))
        case .orange: ColorValue(oklch: OKLCH(l: 0.72, c: 0.17, h: 58))
        case .yellow: ColorValue(oklch: OKLCH(l: 0.88, c: 0.17, h: 100))
        case .green: ColorValue(oklch: OKLCH(l: 0.66, c: 0.17, h: 145))
        case .teal: ColorValue(oklch: OKLCH(l: 0.7, c: 0.12, h: 190))
        case .blue: ColorValue(oklch: OKLCH(l: 0.58, c: 0.17, h: 255))
        case .purple: ColorValue(oklch: OKLCH(l: 0.55, c: 0.2, h: 300))
        case .pink: ColorValue(oklch: OKLCH(l: 0.7, c: 0.16, h: 355))
        case .neutral: ColorValue(oklch: OKLCH(l: 0.6, c: 0, h: 0))
        }
    }
}
