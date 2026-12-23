import Foundation

/// Deterministic constrained palette generator.
///
/// Pipeline (see ENGINE.md for the full rationale):
/// 1. Resolve hue templates for the harmony method and fit them to any locked
///    or seed colors (multi-lock best compromise via `TemplateFitter`).
/// 2. Build a candidate pool from a quasi-random (R_d) sequence over base hue,
///    template choice, lightness placement and variant decisions; lightness
///    and chroma come from profile envelopes, chroma as a fraction of the
///    hue- and lightness-dependent gamut limit.
/// 3. Score every candidate with `PaletteScorer`.
/// 4. Refine the best few with bounded simulated annealing.
/// 5. In semantic mode, repair failing contrast constraints with the nearest
///    perceptual adjustment, then report anything still unsatisfied.
///
/// Locked colors are copied into the output bit-for-bit.
public struct PaletteGenerator: Sendable {
    public let configuration: EngineConfiguration

    public init(configuration: EngineConfiguration = .standard) {
        self.configuration = configuration
    }

    // MARK: - Genes

    /// The parameters behind one swatch, kept so refinement can mutate in
    /// meaningful coordinates (lightness, chroma fraction, hue) rather than RGB.
    struct Gene: Sendable {
        enum Kind: Sendable { case normal, neutral, darkAnchor, locked }
        var kind: Kind
        var l: Double
        var frac: Double
        /// When set, chroma is absolute (neutral roles) rather than a fraction.
        var absoluteChroma: Double?
        var hue: Double
        var lRange: ClosedRange<Double>
        var fracRange: ClosedRange<Double>
        var chromaCap: Double?
        var hueCenter: Double
        var hueWander: Double
        var lockedColor: ColorValue?
    }

    struct Candidate: Sendable {
        var genes: [Gene]
        var colors: [ColorValue]
        var template: HueTemplate
        var base: Double
        var score: Double
    }

    // MARK: - Public entry point

    public func generate(_ request: GenerationRequest,
                         isCancelled: @Sendable () -> Bool = { false }) throws -> GenerationResult {
        let clock = ContinuousClock()
        let start = clock.now
        var rng = SeededGenerator(seed: request.seed)
        let n = request.size

        let envelope = Self.expandedForSize(
            Self.adjustedEnvelope(configuration.envelope(for: request.style), preferences: request.preferences),
            size: n, preferences: request.preferences)
        let templates = request.harmony.templates(custom: request.customHarmony, configuration: configuration)
        let lockedPositions = Set(request.locked.keys)
        let sortedLocks = request.locked.keys.sorted().compactMap { k in request.locked[k].map { (k, $0) } }

        // Hue evidence from locks (weight 1) and seeds (weight 0.6).
        var evidenceHues: [Double] = []
        var evidenceWeights: [Double] = []
        for (_, c) in sortedLocks {
            let lch = c.oklch
            if !lch.isNearNeutral { evidenceHues.append(lch.h); evidenceWeights.append(0.4 + min(0.25, lch.c) * 4) }
        }
        for c in request.seedColors {
            let lch = c.oklch
            if !lch.isNearNeutral { evidenceHues.append(lch.h); evidenceWeights.append(0.6) }
        }
        let fits: [TemplateFitter.Fit?] = templates.map {
            TemplateFitter.fit(template: $0, hues: evidenceHues, weights: evidenceWeights)
        }

        var templateWeights: [Double]
        if request.harmony == .automatic {
            templateWeights = configuration.automaticTemplateWeights(for: request.style)
            if templateWeights.count != templates.count { templateWeights = Array(repeating: 1, count: templates.count) }
        } else {
            templateWeights = Array(repeating: 1, count: templates.count)
        }
        // Prefer templates that accommodate the locks (best compromise).
        for i in templates.indices {
            if let fit = fits[i] { templateWeights[i] *= exp(-pow(fit.rmsDistance / 22, 2)) + 0.02 }
        }

        let semanticPlan: SemanticPlan? = request.roles.map {
            SemanticPlan(roles: $0, theme: request.semanticTheme, style: request.style,
                         textThreshold: request.textContrast, locked: request.locked,
                         anchorCount: templates.first?.anchors.count ?? 1)
        }

        let targetSpread = Self.targetSpread(envelope: envelope, preferences: request.preferences, configuration: configuration)
        let baseContext = PaletteScorer.Context(
            configuration: configuration,
            envelope: envelope,
            targetSpread: targetSpread,
            temperatureTarget: Self.temperatureTarget(envelope: envelope, preferences: request.preferences),
            gamut: request.gamut,
            lockedPositions: lockedPositions,
            recentPalettes: request.recentPalettes.suffix(8).map { $0.map(\.lab) },
            semantic: semanticPlan
        )

        // Seed colors nudge the chroma envelope toward their intensity.
        var workingEnvelope = envelope
        let seedFracs = request.seedColors.map { c -> Double in
            let lch = c.oklch
            let maxC = GamutBoundary.maxChroma(l: lch.l, h: lch.h, space: request.gamut)
            return maxC > 1e-4 ? min(1, lch.c / maxC) : 0
        }
        if !seedFracs.isEmpty {
            let mean = seedFracs.reduce(0, +) / Double(seedFracs.count)
            let lo = ColorMath.lerp(envelope.chromaFraction.lowerBound, max(0, mean - 0.2), 0.35)
            let hi = ColorMath.lerp(envelope.chromaFraction.upperBound, min(1, mean + 0.2), 0.35)
            workingEnvelope.chromaFraction = min(lo, hi)...max(lo, hi)
        }

        // The base-hue region is chosen once per request from the seeded RNG
        // (respecting style and temperature priors); candidates then explore
        // ±28° around it. Choosing the region first keeps hue coverage uniform
        // across seeds instead of letting small scoring differences between
        // hue families pick the same regions over and over.
        let baseCenter = sampleBaseCenter(envelope: workingEnvelope, preferences: request.preferences, rng: &rng)

        let poolSize = min(configuration.maxPool, configuration.basePool + configuration.perColorPool * n)
        var sequence = QuasiRandomSequence(dimensions: 4, offsetFrom: &rng)
        var pool: [Candidate] = []
        pool.reserveCapacity(poolSize)
        var evaluated = 0

        for k in 0..<poolSize {
            if k % 32 == 0, isCancelled() { throw CancellationError() }
            let q = sequence.next()
            let templateIndex = Self.weightedPick(templateWeights, u: q[1])
            let template = templates[templateIndex]
            let base = resolveBase(q: q[0], fit: fits[templateIndex], center: baseCenter, rng: &rng)
            var genes: [Gene]
            var neutrals = Set<Int>()
            if let plan = semanticPlan {
                genes = semanticGenes(plan: plan, template: template, base: base, request: request, rng: &rng)
            } else {
                (genes, neutrals) = paletteGenes(n: n, template: template, base: base, envelope: workingEnvelope,
                                                 targetSpread: targetSpread, sortedLocks: sortedLocks,
                                                 request: request, q: q, rng: &rng)
            }
            var context = baseContext
            context.intentionalNeutrals = neutrals
            let scorer = PaletteScorer(context: context)
            let colors = genes.map { build($0, gamut: request.gamut) }
            let score = scorer.total(colors, template: template, base: base)
            evaluated += 1
            pool.append(Candidate(genes: genes, colors: colors, template: template, base: base, score: score))
        }

        // Keep the best distinct candidates as refinement seeds.
        pool.sort { $0.score > $1.score }
        var seeds: [Candidate] = []
        for c in pool where seeds.count < configuration.refinementChains {
            let tooClose = seeds.contains { s in
                zip(s.colors, c.colors).map { $0.distance(to: $1) }.reduce(0, +) / Double(n) < 0.02
            }
            if !tooClose { seeds.append(c) }
        }
        if seeds.isEmpty, let first = pool.first { seeds = [first] }

        let steps = configuration.baseRefinementSteps + configuration.perColorRefinementSteps * n
        var refinementSteps = 0
        var best: Candidate?
        for (chain, seedCandidate) in seeds.enumerated() {
            var chainRNG = SeededGenerator(seed: request.seed, stream: UInt64(chain + 1))
            let neutrals = Set(seedCandidate.genes.indices.filter {
                seedCandidate.genes[$0].kind == .neutral || seedCandidate.genes[$0].kind == .darkAnchor
            })
            var context = baseContext
            context.intentionalNeutrals = neutrals
            let scorer = PaletteScorer(context: context)
            let refined = try anneal(seedCandidate, steps: steps, scorer: scorer, gamut: request.gamut,
                                     rng: &chainRNG, isCancelled: isCancelled)
            refinementSteps += steps
            evaluated += steps
            if best == nil || refined.score > (best?.score ?? -1) { best = refined }
        }
        guard var winner = best else { throw CancellationError() }

        var finalContext = baseContext
        finalContext.intentionalNeutrals = Set(winner.genes.indices.filter {
            winner.genes[$0].kind == .neutral || winner.genes[$0].kind == .darkAnchor
        })
        let finalScorer = PaletteScorer(context: finalContext)

        winner = separateNearDuplicates(winner, scorer: finalScorer, gamut: request.gamut)

        if let plan = semanticPlan {
            winner.colors = repair(winner.colors, plan: plan, locked: lockedPositions, gamut: request.gamut)
            winner.score = finalScorer.total(winner.colors, template: winner.template, base: winner.base)
        }

        if winner.template.tonalRamp && semanticPlan == nil {
            winner.colors = orderTonalRamp(winner.colors, locked: lockedPositions)
        }

        // Hard guarantees: locks exact, everything finite and in the target gamut.
        for (k, c) in sortedLocks { winner.colors[k] = c }
        for i in 0..<n where !lockedPositions.contains(i) {
            var c = winner.colors[i]
            if !c.isFinite { c = ColorValue(oklch: OKLCH(l: 0.5, c: 0, h: 0)) }
            c = GamutMapper.strictlyReduceChroma(c, to: request.gamut)
            c.authoredSpace = request.gamut == .sRGB || c.isInGamut(.sRGB) ? .sRGB : .displayP3
            winner.colors[i] = c
        }

        let breakdown = finalScorer.breakdown(winner.colors, template: winner.template, base: winner.base)
        let outcomes = semanticPlan?.evaluate(winner.colors).outcomes ?? []
        let elapsed = clock.now - start
        let ms = Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
        let diagnostics = GenerationDiagnostics(
            seed: request.seed, templateName: winner.template.name, baseHue: winner.base,
            terms: breakdown.terms, total: breakdown.total, candidatesEvaluated: evaluated,
            refinementSteps: refinementSteps, durationMilliseconds: ms, constraints: outcomes
        )
        return GenerationResult(colors: winner.colors, roles: request.roles, diagnostics: diagnostics)
    }

    // MARK: - Envelope helpers (shared with the scorer and analysis)

    public static func adjustedEnvelope(_ envelope: StyleEnvelope, preferences: GenerationPreferences) -> StyleEnvelope {
        var e = envelope
        let shift = 0.25 * ColorMath.clamp(preferences.chroma, -1, 1)
        let lo = ColorMath.clamp01(e.chromaFraction.lowerBound + shift)
        let hi = ColorMath.clamp01(e.chromaFraction.upperBound + shift)
        e.chromaFraction = min(lo, hi)...max(max(lo, hi), min(lo, hi) + 0.05)
        if let cap = e.maxAbsoluteChroma { e.maxAbsoluteChroma = cap * (1 + 0.5 * preferences.chroma) }
        let pref = preferences.lightnessRange
        let l0 = max(e.lightness.lowerBound, pref.lowerBound)
        let l1 = min(e.lightness.upperBound, pref.upperBound)
        if l1 - l0 >= 0.06 {
            e.lightness = l0...l1
        } else {
            // The user's range wins when it conflicts with the profile.
            let lo2 = ColorMath.clamp(pref.lowerBound, 0.02, 0.97)
            e.lightness = lo2...max(lo2 + 0.03, min(0.99, pref.upperBound))
        }
        return e
    }

    /// Palettes beyond eight swatches need more room than a narrow style
    /// envelope (e.g. pastel) provides: lightness widens by 0.01 per extra
    /// swatch on each side and the chroma band and cap loosen, so 20 colors
    /// stay distinguishable. The user's lightness range is still respected.
    public static func expandedForSize(_ envelope: StyleEnvelope, size: Int, preferences: GenerationPreferences) -> StyleEnvelope {
        let extra = Double(max(0, size - 8))
        guard extra > 0 else { return envelope }
        var e = envelope
        let grow = 0.01 * extra
        let user = preferences.lightnessRange
        let lo = max(max(0.06, user.lowerBound), e.lightness.lowerBound - grow)
        let hi = min(min(0.98, user.upperBound), e.lightness.upperBound + grow)
        if hi - lo > e.lightness.upperBound - e.lightness.lowerBound { e.lightness = lo...hi }
        let cLo = max(0, e.chromaFraction.lowerBound - 0.012 * extra)
        let cHi = min(1, e.chromaFraction.upperBound + 0.012 * extra)
        e.chromaFraction = cLo...cHi
        if let cap = e.maxAbsoluteChroma { e.maxAbsoluteChroma = cap * (1 + 0.025 * extra) }
        return e
    }

    public static func targetSpread(envelope: StyleEnvelope, preferences: GenerationPreferences,
                                    configuration: EngineConfiguration) -> Double {
        let desired = ColorMath.lerp(configuration.minimumLightnessSpread, configuration.maximumLightnessSpread,
                                     ColorMath.clamp01(preferences.contrast))
        let width = envelope.lightness.upperBound - envelope.lightness.lowerBound
        return min(desired, width * 0.92)
    }

    public static func temperatureTarget(envelope: StyleEnvelope, preferences: GenerationPreferences) -> Double? {
        let user = ColorMath.clamp(preferences.temperature, -1, 1)
        if abs(user) > 0.05 {
            if let t = envelope.temperatureTarget { return (t + user) / 2 }
            return user
        }
        return envelope.temperatureTarget
    }

    static func weightedPick(_ weights: [Double], u: Double) -> Int {
        let total = weights.reduce(0, +)
        guard total > 0 else { return 0 }
        var r = u * total
        for (i, w) in weights.enumerated() {
            r -= w
            if r < 0 { return i }
        }
        return weights.count - 1
    }

    // MARK: - Candidate construction

    static let baseHueWander = 28.0

    private func sampleBaseCenter(envelope: StyleEnvelope, preferences: GenerationPreferences,
                                  rng: inout SeededGenerator) -> Double {
        let u = rng.unit()
        var hue = u * 360
        if let bias = envelope.hueBias, rng.chance(bias.strength) {
            hue = bias.center + (u * 2 - 1) * bias.halfWidth
        }
        let t = ColorMath.clamp(preferences.temperature, -1, 1)
        if abs(t) > 0.05, rng.chance(abs(t) * 0.85) {
            let center = t > 0 ? 50.0 : 235.0
            let width = t > 0 ? 58.0 : 65.0
            hue = center + (u * 2 - 1) * width
        }
        return ColorMath.normalizeHue(hue)
    }

    private func resolveBase(q: Double, fit: TemplateFitter.Fit?, center: Double, rng: inout SeededGenerator) -> Double {
        if let fit {
            return ColorMath.normalizeHue(fit.base + rng.gaussian(deviation: 3))
        }
        return ColorMath.normalizeHue(center + (q * 2 - 1) * Self.baseHueWander)
    }

    private func paletteGenes(n: Int, template: HueTemplate, base: Double, envelope: StyleEnvelope,
                              targetSpread: Double, sortedLocks: [(Int, ColorValue)], request: GenerationRequest,
                              q: [Double], rng: inout SeededGenerator) -> ([Gene], Set<Int>) {
        let lockedPositions = Set(sortedLocks.map(\.0))
        let free = (0..<n).filter { !lockedPositions.contains($0) }
        // Large palettes put several swatches on each anchor, so they need
        // more hue room to stay distinguishable.
        let jitterScale = (0.5 + ColorMath.clamp01(request.preferences.diversity)) * (1 + 0.12 * Double(max(0, n - 8)))
        let jitter = template.jitter * jitterScale
        let lRange = envelope.lightness
        let fracRange = envelope.chromaFraction

        // Slot kinds.
        var kinds = [Gene.Kind](repeating: .normal, count: n)
        for k in lockedPositions { kinds[k] = .locked }
        var available = free
        if !template.tonalRamp && free.count >= 3 {
            if rng.chance(envelope.neutralSlotProbability) {
                let pick = available.remove(at: rng.int(below: available.count))
                kinds[pick] = .neutral
            }
            if available.count >= 3 && envelope.lightness.lowerBound < 0.4 && rng.chance(envelope.darkAnchorProbability) {
                let pick = available.remove(at: rng.int(below: available.count))
                kinds[pick] = .darkAnchor
            }
        }

        // Anchor assignment: anchors not already represented by a lock first.
        let lockedAnchors = Set(sortedLocks.compactMap { (_, c) -> Int? in
            let lch = c.oklch
            return lch.isNearNeutral ? nil : template.nearestAnchorIndex(hue: lch.h, base: base)
        })
        let anchorOrder = template.anchors.indices.filter { !lockedAnchors.contains($0) }
            + template.anchors.indices.filter { lockedAnchors.contains($0) }
        let normalSlots = free.filter { kinds[$0] == .normal }
        var assignment = normalSlots.indices.map { anchorOrder[$0 % anchorOrder.count] }
        // Keep the primary anchor dominant, then scatter positions.
        assignment.sort()
        for i in stride(from: assignment.count - 1, to: 0, by: -1) {
            let j = rng.int(below: i + 1)
            assignment.swapAt(i, j)
        }

        // Lightness plan: n evenly spaced values across the target spread,
        // placed somewhere inside the envelope, minus the values closest to
        // locked lightnesses (so free swatches complement the locks).
        let spread = min(targetSpread, lRange.upperBound - lRange.lowerBound)
        let lowCenter = lRange.lowerBound + spread / 2
        let highCenter = lRange.upperBound - spread / 2
        let center = ColorMath.lerp(lowCenter, max(lowCenter, highCenter), q[2])
        var ls: [Double] = (0..<n).map { i in
            let t = n > 1 ? Double(i) / Double(n - 1) : 0.5
            return center - spread / 2 + spread * t + rng.gaussian(deviation: spread / Double(4 * n))
        }
        for (_, c) in sortedLocks {
            let lockL = c.oklch.l
            if let idx = ls.indices.min(by: { abs(ls[$0] - lockL) < abs(ls[$1] - lockL) }) { ls.remove(at: idx) }
        }
        if !template.tonalRamp {
            for i in stride(from: ls.count - 1, to: 0, by: -1) {
                let j = rng.int(below: i + 1)
                ls.swapAt(i, j)
            }
        } else if q[3] < 0.5 {
            ls.sort(by: >)
        } else {
            ls.sort()
        }

        let heroIndex = (!template.tonalRamp && !normalSlots.isEmpty && rng.chance(0.6)) ? rng.int(below: normalSlots.count) : -1
        let tonalFrac = rng.uniform(fracRange)

        var genes: [Gene] = []
        var neutrals = Set<Int>()
        var lCursor = 0
        var normalCursor = 0
        let userL = request.preferences.lightnessRange
        for i in 0..<n {
            switch kinds[i] {
            case .locked:
                let c = request.locked[i] ?? .black
                let lch = c.oklch
                genes.append(Gene(kind: .locked, l: lch.l, frac: 0, absoluteChroma: lch.c, hue: lch.h,
                                  lRange: lch.l...lch.l, fracRange: 0...0, chromaCap: nil,
                                  hueCenter: lch.h, hueWander: 0, lockedColor: c))
            case .neutral:
                lCursor += 1
                // Neutrals counterbalance the profile: light neutrals for dark
                // palettes, deep ones for light palettes, never doubling up
                // with a dark anchor.
                let envCenter = (lRange.lowerBound + lRange.upperBound) / 2
                let lightProbability = kinds.contains(.darkAnchor) ? 1 : envCenter < 0.4 ? 0.75 : envCenter > 0.75 ? 0.25 : 0.5
                let light = rng.chance(lightProbability)
                // Neutrals sit at the envelope's ends: a near-white, or the
                // deepest tone the style allows (a soft gray for pastels, a
                // near-black for balanced palettes). The user's lightness
                // range always wins.
                let deep = max(0.14, lRange.lowerBound - 0.08)...max(0.24, lRange.lowerBound + 0.02)
                var range = light ? 0.93...0.98 : deep
                range = Self.intersect(range, userL) ?? Self.clampRange(range, to: userL)
                let l = rng.uniform(range)
                let chroma = rng.uniform(0.004...0.02)
                genes.append(Gene(kind: .neutral, l: l, frac: 0, absoluteChroma: chroma, hue: base,
                                  lRange: range, fracRange: 0...0, chromaCap: 0.02, hueCenter: base,
                                  hueWander: 30, lockedColor: nil))
                neutrals.insert(i)
            case .darkAnchor:
                lCursor += 1
                var range = 0.13...0.22
                range = Self.intersect(range, userL) ?? Self.clampRange(range, to: userL)
                let l = rng.uniform(range)
                let chroma = rng.uniform(0.01...0.045)
                let hue = base + template.anchors[0]
                genes.append(Gene(kind: .darkAnchor, l: l, frac: 0, absoluteChroma: chroma, hue: hue,
                                  lRange: range, fracRange: 0...0, chromaCap: 0.05, hueCenter: hue,
                                  hueWander: 20, lockedColor: nil))
                neutrals.insert(i)
            case .normal:
                var l = ColorMath.clamp(lCursor < ls.count ? ls[lCursor] : rng.uniform(lRange), lRange.lowerBound, lRange.upperBound)
                lCursor += 1
                let anchor = assignment.isEmpty ? 0 : assignment[normalCursor % assignment.count]
                let hueCenter = base + template.anchors[anchor]
                let hue = hueCenter + rng.gaussian(deviation: jitter)
                // High-chroma styles pull lightness toward the hue's gamut cusp
                // so yellows stay yellow instead of turning olive.
                if envelope.cuspAttraction > 0 {
                    let cusp = GamutBoundary.cuspLightness(h: hue, space: request.gamut)
                    l = ColorMath.clamp(ColorMath.lerp(l, cusp, envelope.cuspAttraction), lRange.lowerBound, lRange.upperBound)
                }
                var frac: Double
                if template.tonalRamp {
                    frac = ColorMath.clamp(tonalFrac + rng.gaussian(deviation: 0.05), fracRange.lowerBound, fracRange.upperBound)
                } else if normalCursor == heroIndex {
                    frac = fracRange.upperBound
                } else {
                    frac = rng.uniform(fracRange)
                }
                frac = ColorMath.clamp01(frac)
                normalCursor += 1
                genes.append(Gene(kind: .normal, l: l, frac: frac, absoluteChroma: nil, hue: hue,
                                  lRange: lRange, fracRange: fracRange, chromaCap: envelope.maxAbsoluteChroma,
                                  hueCenter: hueCenter, hueWander: max(4, jitter * 2.5), lockedColor: nil))
            }
        }
        return (genes, neutrals)
    }

    private func semanticGenes(plan: SemanticPlan, template: HueTemplate, base: Double,
                               request: GenerationRequest, rng: inout SeededGenerator) -> [Gene] {
        let jitter = template.jitter * (0.5 + ColorMath.clamp01(request.preferences.diversity))
        return plan.envelopes.enumerated().map { i, env in
            if let locked = request.locked[i] {
                let lch = locked.oklch
                return Gene(kind: .locked, l: lch.l, frac: 0, absoluteChroma: lch.c, hue: lch.h,
                            lRange: lch.l...lch.l, fracRange: 0...0, chromaCap: nil,
                            hueCenter: lch.h, hueWander: 0, lockedColor: locked)
            }
            let hueCenter: Double
            let wander: Double
            let hue: Double
            switch env.hue {
            case let .template(anchor, offset):
                hueCenter = base + template.anchors[min(anchor, template.anchors.count - 1)] + offset
                wander = max(4, jitter * 2.5)
                hue = hueCenter + rng.gaussian(deviation: jitter)
            case let .fixed(center, halfWidth):
                hueCenter = center
                wander = halfWidth
                hue = center + rng.uniform(-halfWidth...halfWidth)
            }
            let l = rng.uniform(env.lightness)
            if let cap = env.maxChroma {
                return Gene(kind: .neutral, l: l, frac: 0, absoluteChroma: rng.uniform(0...cap), hue: hue,
                            lRange: env.lightness, fracRange: 0...0, chromaCap: cap,
                            hueCenter: hueCenter, hueWander: wander, lockedColor: nil)
            }
            return Gene(kind: .normal, l: l, frac: rng.uniform(env.chromaFraction), absoluteChroma: nil, hue: hue,
                        lRange: env.lightness, fracRange: env.chromaFraction, chromaCap: nil,
                        hueCenter: hueCenter, hueWander: wander, lockedColor: nil)
        }
    }

    /// Moves `range` to the nearest edge of `bounds` when they don't overlap.
    private static func clampRange(_ range: ClosedRange<Double>, to bounds: ClosedRange<Double>) -> ClosedRange<Double> {
        let lo = ColorMath.clamp(range.lowerBound, bounds.lowerBound, bounds.upperBound)
        let hi = ColorMath.clamp(range.upperBound, bounds.lowerBound, bounds.upperBound)
        return min(lo, hi)...max(lo, hi)
    }

    private static func intersect(_ a: ClosedRange<Double>, _ b: ClosedRange<Double>) -> ClosedRange<Double>? {
        let lo = max(a.lowerBound, b.lowerBound), hi = min(a.upperBound, b.upperBound)
        return lo <= hi ? lo...hi : nil
    }

    func build(_ gene: Gene, gamut: RGBSpace) -> ColorValue {
        if let locked = gene.lockedColor { return locked }
        let l = ColorMath.clamp(gene.l, 0.0, 1.0)
        let h = ColorMath.normalizeHue(gene.hue)
        var c: Double
        if let absolute = gene.absoluteChroma {
            c = absolute
        } else {
            c = gene.frac * GamutBoundary.maxChroma(l: l, h: h, space: gamut)
            if let cap = gene.chromaCap { c = min(c, cap) }
        }
        let color = ColorValue(oklch: OKLCH(l: l, c: c, h: h), authoredSpace: gamut)
        return GamutMapper.strictlyReduceChroma(color, to: gamut)
    }

    // MARK: - Refinement

    private func anneal(_ start: Candidate, steps: Int, scorer: PaletteScorer, gamut: RGBSpace,
                        rng: inout SeededGenerator, isCancelled: @Sendable () -> Bool) throws -> Candidate {
        let mutable = start.genes.indices.filter { start.genes[$0].kind != .locked }
        guard !mutable.isEmpty, steps > 0 else { return start }
        var current = start
        var best = start
        for step in 0..<steps {
            if step % 32 == 0, isCancelled() { throw CancellationError() }
            let progress = Double(step) / Double(steps)
            let temperature = ColorMath.lerp(configuration.initialTemperature, configuration.finalTemperature, progress)
            let index = mutable[rng.int(below: mutable.count)]
            var gene = current.genes[index]
            let r = rng.unit()
            if r < 0.45 {
                gene.l = ColorMath.clamp(gene.l + rng.gaussian(deviation: 0.045), gene.lRange.lowerBound, gene.lRange.upperBound)
            } else if r < 0.75 {
                if let absolute = gene.absoluteChroma {
                    gene.absoluteChroma = ColorMath.clamp(absolute + rng.gaussian(deviation: 0.006), 0, gene.chromaCap ?? 0.05)
                } else {
                    gene.frac = ColorMath.clamp(gene.frac + rng.gaussian(deviation: 0.08), gene.fracRange.lowerBound, gene.fracRange.upperBound)
                }
            } else {
                let proposed = gene.hue + rng.gaussian(deviation: max(3, gene.hueWander * 0.4))
                let offset = ColorMath.signedHueDelta(from: gene.hueCenter, to: proposed)
                gene.hue = gene.hueCenter + ColorMath.clamp(offset, -gene.hueWander, gene.hueWander)
            }
            var next = current
            next.genes[index] = gene
            next.colors[index] = build(gene, gamut: gamut)
            next.score = scorer.total(next.colors, template: next.template, base: next.base)
            let delta = next.score - current.score
            if delta >= 0 || rng.unit() < exp(delta / max(temperature, 1e-6)) {
                current = next
                if current.score > best.score { best = current }
            }
        }
        return best
    }

    // MARK: - Near-duplicate separation

    /// Annealing optimizes the whole palette and can leave one close pair in
    /// large palettes. This pass finds pairs under the duplicate threshold and
    /// moves one unlocked member, inside its own envelope, to the nearby
    /// option that maximizes its distance to every other swatch, accepting it
    /// only if the palette's total score does not drop meaningfully.
    func separateNearDuplicates(_ start: Candidate, scorer: PaletteScorer, gamut: RGBSpace) -> Candidate {
        let threshold = start.template.tonalRamp ? configuration.tonalDuplicateThreshold : configuration.duplicateThreshold
        var current = start
        for _ in 0..<6 {
            var closest: (d: Double, i: Int, j: Int)?
            for i in current.colors.indices {
                for j in current.colors.indices where j > i {
                    guard current.genes[i].kind != .locked || current.genes[j].kind != .locked else { continue }
                    let d = current.colors[i].distance(to: current.colors[j])
                    if d < threshold && d < (closest?.d ?? .infinity) { closest = (d, i, j) }
                }
            }
            guard let pair = closest else { break }
            // Move the more flexible swatch: never a locked one, prefer non-neutrals.
            let movable = [pair.j, pair.i].filter { current.genes[$0].kind != .locked }
                .sorted { (current.genes[$0].kind == .normal ? 0 : 1) < (current.genes[$1].kind == .normal ? 0 : 1) }
            guard let index = movable.first else { break }
            let gene = current.genes[index]
            var bestCandidate: Candidate?
            var bestSeparation = pair.d
            for dl in [-0.09, -0.05, 0, 0.05, 0.09] {
                for dh in [-1.0, -0.5, 0, 0.5, 1.0] {
                    for dc in [-0.15, 0, 0.15] {
                        var g = gene
                        g.l = ColorMath.clamp(gene.l + dl, gene.lRange.lowerBound, gene.lRange.upperBound)
                        g.hue = gene.hueCenter + ColorMath.clamp(ColorMath.signedHueDelta(from: gene.hueCenter, to: gene.hue) + dh * gene.hueWander,
                                                                 -gene.hueWander, gene.hueWander)
                        if let absolute = gene.absoluteChroma {
                            g.absoluteChroma = ColorMath.clamp(absolute + dc * 0.1, 0, gene.chromaCap ?? 0.05)
                        } else {
                            g.frac = ColorMath.clamp(gene.frac + dc, gene.fracRange.lowerBound, gene.fracRange.upperBound)
                        }
                        var next = current
                        next.genes[index] = g
                        next.colors[index] = build(g, gamut: gamut)
                        let separation = next.colors.indices.filter { $0 != index }
                            .map { next.colors[index].distance(to: next.colors[$0]) }.min() ?? 1
                        guard separation > bestSeparation else { continue }
                        next.score = scorer.total(next.colors, template: next.template, base: next.base)
                        if next.score >= current.score - 0.02 {
                            bestSeparation = separation
                            bestCandidate = next
                        }
                    }
                }
            }
            guard let improved = bestCandidate else { break }
            current = improved
        }
        return current
    }

    // MARK: - Semantic repair

    /// Moves failing foreground (or, when the foreground is locked, background)
    /// colors to the nearest lightness that satisfies each contrast constraint.
    func repair(_ colors: [ColorValue], plan: SemanticPlan, locked: Set<Int>, gamut: RGBSpace) -> [ColorValue] {
        var out = colors
        for _ in 0..<2 {
            for constraint in plan.constraints {
                switch constraint {
                case let .contrast(fg, bg, minimum):
                    guard Contrast.ratio(out[fg], out[bg]) < minimum else { continue }
                    if !locked.contains(fg),
                       let adj = Contrast.nearestCompliant(adjusting: out[fg], against: out[bg], targetRatio: minimum + 0.02, space: gamut) {
                        out[fg] = adj.color
                    } else if !locked.contains(bg),
                              let adj = Contrast.nearestCompliant(adjusting: out[bg], against: out[fg], targetRatio: minimum + 0.02, space: gamut) {
                        out[bg] = adj.color
                    }
                case let .readableOn(surface, candidates, minimum):
                    let best = candidates.map { Contrast.ratio(out[$0], out[surface]) }.max() ?? 1
                    guard best < minimum, !locked.contains(surface) else { continue }
                    let options = candidates.compactMap {
                        Contrast.nearestCompliant(adjusting: out[surface], against: out[$0], targetRatio: minimum + 0.02, space: gamut)
                    }
                    if let pick = options.min(by: { $0.distance < $1.distance }), pick.distance < 0.18 {
                        out[surface] = pick.color
                    }
                default:
                    continue
                }
            }
        }
        return out
    }

    private func orderTonalRamp(_ colors: [ColorValue], locked: Set<Int>) -> [ColorValue] {
        let free = colors.indices.filter { !locked.contains($0) }
        let sorted = free.map { colors[$0] }.sorted { $0.oklch.l > $1.oklch.l }
        var out = colors
        for (slot, color) in zip(free, sorted) { out[slot] = color }
        return out
    }
}
