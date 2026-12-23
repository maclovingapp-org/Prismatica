import Foundation

/// The weighted scoring model used to rank candidate palettes.
///
/// Every term returns a score in 0…1 where 1 is ideal; the total is the
/// weighted mean of the terms that apply. Terms and weights are documented on
/// `EngineConfiguration.Weights` and `ScoreTerm`, and `PaletteScorer.breakdown`
/// exposes the per-term values so tests and the diagnostics UI can show *why*
/// a palette ranked where it did.
public struct PaletteScorer: Sendable {
    public struct Context: Sendable {
        public var configuration: EngineConfiguration
        public var envelope: StyleEnvelope
        public var targetSpread: Double
        public var temperatureTarget: Double?
        public var gamut: RGBSpace
        public var lockedPositions: Set<Int>
        /// Positions deliberately generated as neutrals / dark anchors; they are
        /// exempt from envelope and accidental-neutral checks.
        public var intentionalNeutrals: Set<Int>
        public var recentPalettes: [[OKLab]]
        public var semantic: SemanticPlan?

        public init(configuration: EngineConfiguration, envelope: StyleEnvelope, targetSpread: Double,
                    temperatureTarget: Double?, gamut: RGBSpace, lockedPositions: Set<Int> = [],
                    intentionalNeutrals: Set<Int> = [], recentPalettes: [[OKLab]] = [], semantic: SemanticPlan? = nil) {
            self.configuration = configuration
            self.envelope = envelope
            self.targetSpread = targetSpread
            self.temperatureTarget = temperatureTarget
            self.gamut = gamut
            self.lockedPositions = lockedPositions
            self.intentionalNeutrals = intentionalNeutrals
            self.recentPalettes = recentPalettes
            self.semantic = semantic
        }
    }

    public let context: Context

    public init(context: Context) { self.context = context }

    /// Convenience context for scoring an arbitrary palette under a style
    /// (used by analysis and the fixture-corpus tests).
    public static func context(for style: StyleProfile, preferences: GenerationPreferences = .neutral,
                               configuration: EngineConfiguration = .standard, gamut: RGBSpace = .sRGB) -> Context {
        let envelope = PaletteGenerator.adjustedEnvelope(configuration.envelope(for: style), preferences: preferences)
        return Context(configuration: configuration, envelope: envelope,
                       targetSpread: PaletteGenerator.targetSpread(envelope: envelope, preferences: preferences, configuration: configuration),
                       temperatureTarget: PaletteGenerator.temperatureTarget(envelope: envelope, preferences: preferences),
                       gamut: gamut)
    }

    struct Features {
        let colors: [ColorValue]
        let lch: [OKLCH]
        let labs: [OKLab]
        let fracs: [Double]

        init(_ colors: [ColorValue], gamut: RGBSpace) {
            self.colors = colors
            labs = colors.map(\.lab)
            lch = labs.map(\.lch)
            fracs = lch.map { c in
                let maxC = GamutBoundary.maxChroma(l: c.l, h: c.h, space: gamut)
                return maxC > 1e-4 ? min(1.2, c.c / maxC) : 0
            }
        }
    }

    // MARK: Public API

    public func total(_ colors: [ColorValue], template: HueTemplate, base: Double) -> Double {
        let f = Features(colors, gamut: context.gamut)
        var weighted = 0.0, total = 0.0
        for (_, score, weight) in evaluate(f, template: template, base: base) {
            weighted += score * weight
            total += weight
        }
        return total > 0 ? weighted / total : 0
    }

    public func breakdown(_ colors: [ColorValue], template: HueTemplate, base: Double) -> (terms: [ScoreTerm: TermScore], total: Double) {
        let f = Features(colors, gamut: context.gamut)
        var terms: [ScoreTerm: TermScore] = [:]
        var weighted = 0.0, total = 0.0
        for (term, score, weight) in evaluate(f, template: template, base: base) {
            terms[term] = TermScore(score: score, weight: weight)
            weighted += score * weight
            total += weight
        }
        return (terms, total > 0 ? weighted / total : 0)
    }

    // MARK: Terms

    private func evaluate(_ f: Features, template: HueTemplate, base: Double) -> [(ScoreTerm, Double, Double)] {
        let w = context.configuration.weights
        var out: [(ScoreTerm, Double, Double)] = []
        let n = f.colors.count
        if let plan = context.semantic {
            let brand = plan.brandPositions
            if !brand.isEmpty { out.append((.harmony, harmony(f, template: template, base: base, mask: brand), w.harmony)) }
            out.append((.separation, separation(f, tonal: false), w.separation))
            out.append((.duplicates, duplicates(f, tonal: false), w.duplicates))
            out.append((.gamutFragility, gamutFragility(f), w.gamutFragility))
            out.append((.semantic, plan.score(f.colors), w.semantic))
            if let target = context.temperatureTarget {
                out.append((.temperature, temperature(f, target: target, mask: brand), w.temperature))
            }
            if let novelty = novelty(f) { out.append((.novelty, novelty, w.novelty)) }
            return out
        }
        let tonal = template.tonalRamp
        out.append((.harmony, harmony(f, template: template, base: base, mask: Array(0..<n)), w.harmony))
        out.append((.separation, separation(f, tonal: tonal), w.separation))
        out.append((.lightnessRhythm, lightnessRhythm(f, tonal: tonal), w.lightnessRhythm))
        out.append((.chromaBalance, chromaBalance(f, tonal: tonal), w.chromaBalance))
        if let target = context.temperatureTarget {
            out.append((.temperature, temperature(f, target: target, mask: Array(0..<n)), w.temperature))
        }
        if let fit = profileFit(f) { out.append((.profileFit, fit, w.profileFit)) }
        out.append((.duplicates, duplicates(f, tonal: tonal), w.duplicates))
        out.append((.gamutFragility, gamutFragility(f), w.gamutFragility))
        if let novelty = novelty(f) { out.append((.novelty, novelty, w.novelty)) }
        out.append((.aesthetic, aesthetic(f, template: template, base: base), w.aesthetic))
        return out
    }

    /// Chroma-weighted Gaussian fit of each chromatic hue to its nearest
    /// template anchor, blended with anchor coverage so a "triadic" request
    /// actually uses more than one anchor.
    func harmony(_ f: Features, template: HueTemplate, base: Double, mask: [Int]) -> Double {
        let chromatic = mask.filter { !f.lch[$0].isNearNeutral }
        guard !chromatic.isEmpty else { return template.tonalRamp ? 0.85 : 0.55 }
        let sigma = max(template.jitter * 1.6, 7)
        var fit = 0.0, weight = 0.0
        var used = Set<Int>()
        for i in chromatic {
            let d = template.distanceToNearestAnchor(hue: f.lch[i].h, base: base)
            let wi = 0.3 + min(1, f.fracs[i])
            fit += wi * exp(-(d / sigma) * (d / sigma))
            weight += wi
            if d < sigma * 2.5 { used.insert(template.nearestAnchorIndex(hue: f.lch[i].h, base: base)) }
        }
        let possible = min(template.anchors.count, chromatic.count)
        let coverage = possible > 0 ? Double(used.count) / Double(possible) : 1
        return 0.8 * (fit / weight) + 0.2 * coverage
    }

    func separationTarget(n: Int, tonal: Bool) -> Double {
        tonal ? ColorMath.clamp(0.6 / Double(n), 0.035, 0.12) : ColorMath.clamp(0.2 - 0.012 * Double(n), 0.07, 0.16)
    }

    func separation(_ f: Features, tonal: Bool) -> Double {
        let n = f.labs.count
        guard n > 1 else { return 1 }
        var minD = Double.infinity
        var nearest = [Double](repeating: .infinity, count: n)
        for i in 0..<n {
            for j in (i + 1)..<n {
                let d = f.labs[i].distance(to: f.labs[j])
                nearest[i] = min(nearest[i], d)
                nearest[j] = min(nearest[j], d)
                if context.lockedPositions.contains(i) && context.lockedPositions.contains(j) { continue }
                minD = min(minD, d)
            }
        }
        if minD == .infinity { return 1 }
        let meanNN = nearest.reduce(0, +) / Double(n)
        let t = separationTarget(n: n, tonal: tonal)
        return 0.7 * ColorMath.smoothstep(0.3 * t, t, minD) + 0.3 * ColorMath.smoothstep(0.5 * t, 2 * t, meanNN)
    }

    func duplicates(_ f: Features, tonal: Bool) -> Double {
        let threshold = tonal ? context.configuration.tonalDuplicateThreshold : context.configuration.duplicateThreshold
        var count = 0
        for i in 0..<f.labs.count {
            for j in (i + 1)..<f.labs.count {
                if context.lockedPositions.contains(i) && context.lockedPositions.contains(j) { continue }
                if f.labs[i].distance(to: f.labs[j]) < threshold { count += 1 }
            }
        }
        return max(0, 1 - 0.5 * Double(count))
    }

    func lightnessRhythm(_ f: Features, tonal: Bool) -> Double {
        let ls = f.lch.map(\.l).sorted()
        guard ls.count > 1, let lo = ls.first, let hi = ls.last else { return 1 }
        let spread = hi - lo
        let target = context.targetSpread
        let spreadScore: Double
        if spread < target {
            spreadScore = 1 - min(1, (target - spread) / max(0.12, target * 0.6))
        } else {
            spreadScore = 1 - min(0.5, (spread - target) / 0.6)
        }
        guard ls.count > 2 else { return spreadScore }
        var gaps: [Double] = []
        for i in 1..<ls.count { gaps.append(ls[i] - ls[i - 1]) }
        let mean = gaps.reduce(0, +) / Double(gaps.count)
        let variance = gaps.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(gaps.count)
        let cv = mean > 1e-6 ? variance.squareRoot() / mean : 2
        let evenness = 1 - min(1, cv / 1.6)
        return tonal ? 0.4 * spreadScore + 0.6 * evenness : 0.6 * spreadScore + 0.4 * evenness
    }

    func chromaBalance(_ f: Features, tonal: Bool) -> Double {
        let free = (0..<f.fracs.count).filter { !context.intentionalNeutrals.contains($0) }
        guard !free.isEmpty else { return 1 }
        let fracs = free.map { min(1, f.fracs[$0]) }
        let mean = fracs.reduce(0, +) / Double(fracs.count)
        let env = context.envelope.chromaFraction
        let center = (env.lowerBound + env.upperBound) / 2
        var fit = 1 - min(1, abs(mean - center) / 0.45)
        let meanAbs = free.map { f.lch[$0].c }.reduce(0, +) / Double(free.count)
        if meanAbs < 0.025 && env.lowerBound > 0.1 { fit *= 0.3 }
        if tonal || fracs.count < 3 { return fit }
        let variance = fracs.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(fracs.count)
        let variety = ColorMath.smoothstep(0.03, 0.12, variance.squareRoot())
        // Profiles with narrow chroma envelopes (neon, vivid) need less variety.
        let varietyWeight = (env.upperBound - env.lowerBound) < 0.2 ? 0.1 : 0.35
        return (1 - varietyWeight) * fit + varietyWeight * variety
    }

    func temperature(_ f: Features, target: Double, mask: [Int]) -> Double {
        let warmth = Temperature.paletteWarmth(mask.map { f.lch[$0] })
        return 1 - min(1, abs(warmth - target) / 1.2)
    }

    func profileFit(_ f: Features) -> Double? {
        let env = context.envelope
        let free = (0..<f.lch.count).filter { !context.lockedPositions.contains($0) && !context.intentionalNeutrals.contains($0) }
        guard !free.isEmpty else { return nil }
        var total = 0.0
        for i in free {
            let c = f.lch[i]
            var s = 0.0, parts = 2.0
            let lMiss = c.l < env.lightness.lowerBound ? env.lightness.lowerBound - c.l : max(0, c.l - env.lightness.upperBound)
            s += 1 - min(1, max(0, lMiss - 0.03) / 0.12)
            let fr = f.fracs[i]
            let fMiss = fr < env.chromaFraction.lowerBound ? env.chromaFraction.lowerBound - fr : max(0, fr - env.chromaFraction.upperBound)
            s += 1 - min(1, max(0, fMiss - 0.06) / 0.25)
            if let bias = env.hueBias, !c.isNearNeutral {
                parts += 1
                let miss = max(0, ColorMath.hueDistance(c.h, bias.center) - bias.halfWidth - 15)
                s += 1 - min(1, miss / 45)
            }
            total += s / parts
        }
        return total / Double(free.count)
    }

    func gamutFragility(_ f: Features) -> Double {
        let env = context.envelope
        let tolerant = env.chromaFraction.lowerBound >= 0.85
        let free = (0..<f.colors.count).filter { !context.lockedPositions.contains($0) }
        guard !free.isEmpty else { return 1 }
        var fragility = 0.0
        for i in free {
            var frag = ColorMath.smoothstep(0.94, 1.0, f.fracs[i]) * (tolerant ? 0.3 : 1)
            if context.gamut == .displayP3 && !f.colors[i].isInGamut(.sRGB) {
                let loss = f.colors[i].distance(to: f.colors[i].mapped(to: .sRGB))
                frag += 0.5 * min(1, loss / 0.1)
            }
            fragility += min(1, frag)
        }
        return 1 - fragility / Double(free.count)
    }

    func novelty(_ f: Features) -> Double? {
        let free = (0..<f.labs.count).filter { !context.lockedPositions.contains($0) }
        guard !context.recentPalettes.isEmpty, !free.isEmpty else { return nil }
        var closest = Double.infinity
        for recent in context.recentPalettes where !recent.isEmpty {
            var sum = 0.0
            for i in free {
                sum += recent.map { f.labs[i].distance(to: $0) }.min() ?? 0
            }
            closest = min(closest, sum / Double(free.count))
        }
        guard closest.isFinite else { return nil }
        let r = context.configuration.noveltyDistance
        return ColorMath.smoothstep(r.lowerBound, r.upperBound, closest)
    }

    /// Penalties for failure shapes that metric terms miss.
    func aesthetic(_ f: Features, template: HueTemplate, base: Double) -> Double {
        let env = context.envelope
        let n = f.colors.count
        var penalty = 0.0
        let free = (0..<n).filter { !context.lockedPositions.contains($0) }

        // Five equally loud colors.
        if n >= 4 {
            let loud = (0..<n).filter { f.fracs[$0] > 0.82 && (0.45...0.85).contains(f.lch[$0].l) }.count
            let excess = Double(loud) / Double(n) - env.loudTolerance
            if excess > 0 { penalty += min(0.45, excess * 1.1) }
        }
        // Muddy mid-lightness clustering.
        let muddy = (0..<n).filter { (0.4...0.63).contains(f.lch[$0].l) && (0.03...0.09).contains(f.lch[$0].c) }.count
        if n >= 3 && muddy >= max(3, Int((Double(n) * 0.5).rounded(.up))) {
            penalty += 0.3 * (1 - env.mudTolerance * 0.5)
        }
        // Accidental near-neutrals: neither clearly gray nor clearly colored.
        let band = context.configuration.accidentalNeutralBand
        for i in free where !context.intentionalNeutrals.contains(i) && band.contains(f.lch[i].c) {
            penalty += 0.1 * (1 - env.mudTolerance)
        }
        // One unrelated outlier.
        if !template.tonalRamp {
            let chromatic = (0..<n).filter { !f.lch[$0].isNearNeutral }
            if chromatic.count >= 3 {
                for i in chromatic {
                    let nearestOther = chromatic.filter { $0 != i }.map { ColorMath.hueDistance(f.lch[i].h, f.lch[$0].h) }.min() ?? 0
                    let anchorD = template.distanceToNearestAnchor(hue: f.lch[i].h, base: base)
                    if nearestOther > 70 && anchorD > 35 { penalty += 0.35 }
                }
            }
        }
        return max(0, 1 - penalty)
    }
}
