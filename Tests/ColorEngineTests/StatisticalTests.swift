import Foundation
import Testing
import ColorEngine

/// Distribution-level properties measured over many seeds. Thresholds are
/// deliberately loose (they guard against regressions such as a collapsed
/// hue distribution or a style profile that stops meaning anything), and every
/// test prints the measured values so drift is visible in CI logs.
@Suite("Statistical properties over many seeds")
struct StatisticalTests {
    static let generator = PaletteGenerator()

    static func palettes(_ count: Int, seedBase: UInt64 = 0,
                         _ make: (UInt64) -> GenerationRequest) async throws -> [GenerationResult] {
        try await generateAll((0..<UInt64(count)).map { make(seedBase &+ $0 &* 0x9E37_79B9) }, generator: generator)
    }

    struct StyleSummary {
        let meanL: Double
        let meanC: Double
        let warmth: Double
        let meanMinSeparation: Double
    }

    static func summarize(_ results: [GenerationResult]) -> StyleSummary {
        let lch = results.map { $0.colors.map(\.oklch) }
        return StyleSummary(
            meanL: Stats.mean(lch.map { Stats.mean($0.map(\.l)) }),
            meanC: Stats.mean(lch.map { Stats.mean($0.map(\.c)) }),
            warmth: Stats.mean(lch.map { Temperature.paletteWarmth($0) }),
            meanMinSeparation: Stats.mean(results.map { Stats.minimumPairwiseDistance($0.colors) })
        )
    }

    @Test("Balanced/automatic over 300 seeds: distinct, separated, in gamut, hues spread around the wheel")
    func balancedDistribution() async throws {
        let results = try await Self.palettes(300) { GenerationRequest(size: 5, seed: $0) }
        // Repeat rate.
        let distinct = Set(results.map { $0.colors.map(\.hex) })
        #expect(distinct.count == results.count, "\(results.count - distinct.count) repeated palettes")
        // Near-repeats (perceptually almost the same palette).
        var nearRepeats = 0
        for i in results.indices {
            for j in results.indices where j > i
                && PaletteSimilarity.distance(results[i].colors, results[j].colors) < 0.03 {
                nearRepeats += 1
            }
        }
        #expect(nearRepeats <= 3, "\(nearRepeats) near-repeat pairs")
        // Separation.
        let minSeps = results.map { Stats.minimumPairwiseDistance($0.colors) }
        let meanMinSep = Stats.mean(minSeps)
        #expect(meanMinSep > 0.12)
        #expect(Stats.percentile(minSeps, 0.05) > 0.05)
        // Gamut.
        let outOfGamut = results.flatMap(\.colors).filter { !$0.isInGamut(.sRGB) }.count
        #expect(outOfGamut == 0)
        // Hue coverage: base hues in every 30° sector.
        var sectors = [Int](repeating: 0, count: 12)
        for r in results { sectors[Int(r.diagnostics.baseHue / 30) % 12] += 1 }
        let templates = Dictionary(grouping: results, by: \.diagnostics.templateName).mapValues(\.count)
        print("STATS balanced: distinct \(distinct.count)/300, near-repeats \(nearRepeats), mean min ΔEOK \(String(format: "%.3f", meanMinSep)), p5 \(String(format: "%.3f", Stats.percentile(minSeps, 0.05))), base-hue sectors \(sectors), templates \(templates)")
        // Chromatic hues of all swatches (not just base) cover the wheel too.
        var swatchSectors = [Int](repeating: 0, count: 12)
        for c in results.flatMap(\.colors).map(\.oklch) where c.c > 0.05 { swatchSectors[Int(c.h / 30) % 12] += 1 }
        print("STATS balanced swatch-hue sectors (30° each, from 0°): \(swatchSectors)")
        // Regression guard: every part of the wheel stays reachable and no
        // sector takes over.
        #expect(sectors.min() ?? 0 >= 3, "base hue sectors \(sectors)")
        #expect(sectors.max() ?? 0 <= 90, "base hue sectors \(sectors)")
        #expect(swatchSectors.min() ?? 0 >= 10, "swatch hue sectors \(swatchSectors)")
        // Every 30° sector gets at least a third of its uniform share.
        #expect(sectors.min() ?? 0 >= 8, "base hue sectors \(sectors)")
        #expect(swatchSectors.min() ?? 0 >= swatchSectors.reduce(0, +) / 36, "swatch hue sectors \(swatchSectors)")
    }

    @Test("Non-tonal harmony methods keep swatches apart", arguments: [
        HarmonyMethod.analogous, .complementary, .splitComplementary, .triadic, .tetradic,
    ])
    func separationByMethod(method: HarmonyMethod) async throws {
        let results = try await Self.palettes(24, seedBase: 7) { GenerationRequest(size: 6, harmony: method, seed: $0) }
        let minSeps = results.map { Stats.minimumPairwiseDistance($0.colors) }
        print(String(format: "STATS %@ size 6: mean min ΔEOK %.3f, worst %.3f", method.rawValue, Stats.mean(minSeps), minSeps.min() ?? 0))
        #expect(Stats.mean(minSeps) > 0.08)
        #expect((minSeps.min() ?? 0) > 0.03)
    }

    @Test("Style profiles produce measurably different palettes")
    func styleProfilesDiffer() async throws {
        var summaries: [StyleProfile: StyleSummary] = [:]
        for style in StyleProfile.allCases {
            let results = try await Self.palettes(24, seedBase: 1000) { GenerationRequest(size: 5, style: style, seed: $0) }
            let s = Self.summarize(results)
            summaries[style] = s
            print(String(format: "STATS style %-8@ mean L %.3f  mean C %.3f  warmth %+.3f  mean min ΔEOK %.3f",
                         style.rawValue as NSString, s.meanL, s.meanC, s.warmth, s.meanMinSeparation))
        }
        func s(_ style: StyleProfile) -> StyleSummary { summaries[style]! }
        // Lightness.
        #expect(s(.pastel).meanL > 0.78)
        #expect(s(.light).meanL > 0.7)
        #expect(s(.dark).meanL < 0.42)
        #expect(s(.pastel).meanL > s(.dark).meanL + 0.35)
        #expect(s(.light).meanL > s(.balanced).meanL)
        #expect(s(.dark).meanL < s(.balanced).meanL)
        // Chroma.
        #expect(s(.vivid).meanC > s(.muted).meanC * 2)
        #expect(s(.neon).meanC > s(.muted).meanC * 2)
        #expect(s(.vivid).meanC > s(.balanced).meanC)
        #expect(s(.pastel).meanC < s(.vivid).meanC)
        #expect(s(.muted).meanC < s(.balanced).meanC)
        // Temperature.
        #expect(s(.warm).warmth > 0.5)
        #expect(s(.cool).warmth < -0.5)
        #expect(s(.warm).warmth > s(.cool).warmth + 1)
        #expect(s(.earthy).warmth > 0.2)
    }

    @Test("Temperature preference moves palette warmth")
    func temperaturePreference() async throws {
        func warmth(_ t: Double) async throws -> Double {
            var prefs = GenerationPreferences()
            prefs.temperature = t
            let results = try await Self.palettes(24, seedBase: 2000) { GenerationRequest(size: 5, preferences: prefs, seed: $0) }
            return Self.summarize(results).warmth
        }
        let cool = try await warmth(-1), neutral = try await warmth(0), warm = try await warmth(1)
        print(String(format: "STATS temperature preference −1/0/+1 → warmth %+.3f / %+.3f / %+.3f", cool, neutral, warm))
        #expect(cool < neutral && neutral < warm)
        #expect(warm - cool > 0.8)
    }

    @Test("Monochromatic and shades palettes have a small hue spread")
    func monochromaticHueSpread() async throws {
        for method in [HarmonyMethod.monochromatic, .shades] {
            let results = try await Self.palettes(24, seedBase: 3000) { GenerationRequest(size: 6, harmony: method, seed: $0) }
            let spreads = results.map { Stats.hueSpread($0.colors, minimumChroma: 0.04) }
            print(String(format: "STATS %@ hue spread: mean %.1f°, p95 %.1f°, max %.1f°", method.rawValue,
                         Stats.mean(spreads), Stats.percentile(spreads, 0.95), spreads.max() ?? 0))
            #expect(Stats.mean(spreads) < 12)
            #expect(Stats.percentile(spreads, 0.95) < 25)
            // Tonal ramps are ordered light → dark.
            for r in results {
                let ls = r.colors.map(\.oklch.l)
                #expect(ls == ls.sorted(by: >), "\(r.colors.map(\.hex))")
            }
        }
        // Compare: a triadic palette spreads far more.
        let triadic = try await Self.palettes(12, seedBase: 3000) { GenerationRequest(size: 6, harmony: .triadic, seed: $0) }
        #expect(Stats.mean(triadic.map { Stats.hueSpread($0.colors, minimumChroma: 0.04) }) > 60)
    }

    @Test("Passing recent palettes steers away from them")
    func novelty() async throws {
        let seeds = (UInt64(0)..<24).map { 4000 + $0 }
        func request(_ seed: UInt64, recent: [[ColorValue]] = []) -> GenerationRequest {
            GenerationRequest(size: 5, style: .pastel, recentPalettes: recent, seed: seed)
        }
        let previous = try await generateAll(seeds.map { request($0) }).map(\.colors)
        // Same seed again: without history it repeats exactly; with history it must move.
        let repeats = try await generateAll(seeds.map { request($0) }).map(\.colors)
        let novel = try await generateAll(zip(seeds, previous).map { request($0, recent: [$1]) }).map(\.colors)
        // Next seed (the normal "generate again" flow), with and without history.
        let next = try await generateAll(seeds.map { request($0 + 1000) }).map(\.colors)
        let nextNovel = try await generateAll(zip(seeds, previous).map { request($0 + 1000, recent: [$1]) }).map(\.colors)

        let baselineDistances = zip(repeats, previous).map { PaletteSimilarity.distance($0, $1) }
        let novelDistances = zip(novel, previous).map { PaletteSimilarity.distance($0, $1) }
        let crossBaseline = zip(next, previous).map { PaletteSimilarity.distance($0, $1) }
        let crossNovel = zip(nextNovel, previous).map { PaletteSimilarity.distance($0, $1) }
        print(String(format: "STATS novelty (pastel): same seed %.3f → %.3f; next seed %.3f → %.3f mean Chamfer ΔEOK to the recent palette",
                     Stats.mean(baselineDistances), Stats.mean(novelDistances), Stats.mean(crossBaseline), Stats.mean(crossNovel)))
        #expect(baselineDistances.allSatisfy { $0 == 0 })
        #expect(Stats.mean(novelDistances) > 0.04)
        #expect(novelDistances.filter { $0 > 0.02 }.count >= 21)
        #expect(Stats.mean(crossNovel) >= Stats.mean(crossBaseline))
    }

    @Test("Generation never fails gamut or finiteness across styles, sizes and gamuts")
    func noSystematicFailures() async throws {
        let requests = (0..<150).map { i in
            GenerationRequest(size: 2 + (i * 7) % 11, style: StyleProfile.allCases[i % StyleProfile.allCases.count],
                              gamut: i % 3 == 0 ? .displayP3 : .sRGB, seed: UInt64(5000 + i))
        }
        // Breadth sweep: the quick search runs the same pipeline at a fraction of the cost.
        let results = try await generateAll(requests, generator: PaletteGenerator(configuration: GeneratorTests.quickSearch))
        for (request, result) in zip(requests, results) { expectWellFormed(result, for: request) }
        #expect(results.reduce(0) { $0 + $1.colors.count } > 750)
    }
}
