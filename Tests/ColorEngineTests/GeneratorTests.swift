import Foundation
import Testing
import ColorEngine

/// Checks every hard guarantee the generator makes about its output.
func expectWellFormed(_ result: GenerationResult, for request: GenerationRequest,
                      sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(result.colors.count == request.size, sourceLocation: sourceLocation)
    for (i, color) in result.colors.enumerated() {
        if let locked = request.locked[i] {
            #expect(color == locked, "lock at \(i) not preserved bit-for-bit", sourceLocation: sourceLocation)
            continue
        }
        #expect(color.allRepresentationsFinite, "non-finite color at \(i)", sourceLocation: sourceLocation)
        #expect(color.isInGamut(request.gamut), "\(color) at \(i) outside \(request.gamut)", sourceLocation: sourceLocation)
        #expect(color.alpha == 1, sourceLocation: sourceLocation)
        let expectedSpace: RGBSpace = request.gamut == .sRGB || color.isInGamut(.sRGB) ? .sRGB : .displayP3
        #expect(color.authoredSpace == expectedSpace, sourceLocation: sourceLocation)
    }
    #expect(result.roles == request.roles, sourceLocation: sourceLocation)
    #expect(result.diagnostics.seed == request.seed, sourceLocation: sourceLocation)
    #expect(result.diagnostics.total.isFinite && (0...1).contains(result.diagnostics.total), sourceLocation: sourceLocation)
    for (_, term) in result.diagnostics.terms {
        #expect((0...1).contains(term.score), sourceLocation: sourceLocation)
    }
}

@Suite("Palette generator — guarantees")
struct GeneratorTests {
    let generator = PaletteGenerator()

    @Test("Identical requests give identical palettes, across calls and fresh instances")
    func determinism() throws {
        let requests = [
            GenerationRequest(size: 5, seed: 1),
            GenerationRequest(size: 9, harmony: .triadic, style: .vivid, seed: 77),
            GenerationRequest(size: 4, locked: [1: hex("#1E88E5")], style: .muted, seed: 3),
            GenerationRequest(size: 6, style: .neon, gamut: .displayP3, seed: 12),
            GenerationRequest(size: 7, roles: SemanticRole.defaultRoles(forSize: 7), seed: 5),
        ]
        for request in requests {
            let a = try generator.generate(request)
            let b = try generator.generate(request)
            let c = try PaletteGenerator().generate(request)
            let d = try PaletteGenerator(configuration: .standard).generate(request)
            #expect(a.colors == b.colors)
            #expect(a.colors == c.colors)
            #expect(a.colors == d.colors)
            #expect(a.diagnostics.total == c.diagnostics.total)
            #expect(a.diagnostics.baseHue == c.diagnostics.baseHue)
            #expect(a.diagnostics.templateName == c.diagnostics.templateName)
            #expect(a.diagnostics.constraints == c.diagnostics.constraints)
            // Round-tripping the request through Codable changes nothing.
            let decoded = try JSONDecoder().decode(GenerationRequest.self, from: JSONEncoder().encode(request))
            #expect(try generator.generate(decoded).colors == a.colors)
        }
    }

    @Test("Concurrent generation is deterministic")
    func concurrentDeterminism() async throws {
        let request = GenerationRequest(size: 6, style: .earthy, seed: 404)
        let reference = try generator.generate(request).colors
        let results = try await withThrowingTaskGroup(of: [ColorValue].self) { group in
            for _ in 0..<6 { group.addTask { try PaletteGenerator().generate(request).colors } }
            return try await group.reduce(into: []) { $0.append($1) }
        }
        #expect(results.allSatisfy { $0 == reference })
    }

    @Test("Different seeds give different palettes")
    func seedsDiffer() throws {
        let a = try generator.generate(GenerationRequest(size: 5, seed: 1)).colors
        let b = try generator.generate(GenerationRequest(size: 5, seed: 2)).colors
        #expect(a != b)
    }

    @Test("Random lock sets are reproduced bit-for-bit at their positions", arguments: [UInt64(1), 2, 3, 4])
    func locksPreserved(batch: UInt64) throws {
        var rng = SeededGenerator(seed: 500 + batch)
        for trial in 0..<12 {
            let size = 2 + rng.int(below: 11)
            let lockCount = 1 + rng.int(below: min(4, size))
            var positions = Array(0..<size)
            for i in stride(from: positions.count - 1, to: 0, by: -1) { positions.swapAt(i, rng.int(below: i + 1)) }
            var locked: [Int: ColorValue] = [:]
            for p in positions.prefix(lockCount) {
                // Mix of sRGB picks, wide-gamut P3 picks and near-neutrals.
                switch rng.int(below: 3) {
                case 0: locked[p] = rng.srgbColor()
                case 1: locked[p] = ColorValue(rgb: rng.rgb(), space: .displayP3)
                default: locked[p] = oklch(rng.unit(), rng.uniform(0...0.02), rng.uniform(0...360))
                }
            }
            let style = StyleProfile.allCases[rng.int(below: StyleProfile.allCases.count)]
            let harmony = HarmonyMethod.allCases[rng.int(below: HarmonyMethod.allCases.count)]
            let gamut: RGBSpace = rng.chance(0.3) ? .displayP3 : .sRGB
            let request = GenerationRequest(size: size, locked: locked, harmony: harmony, style: style,
                                            gamut: gamut, seed: batch * 1000 + UInt64(trial))
            let result = try generator.generate(request)
            expectWellFormed(result, for: request)
            for (position, color) in locked {
                #expect(result.colors[position] == color)
                #expect(result.colors[position].lab == color.lab && result.colors[position].authoredSpace == color.authoredSpace)
            }
        }
    }

    /// Same pipeline and code paths as `.standard`, with a much smaller
    /// search budget; used where a test needs breadth (shape, gamut,
    /// finiteness) rather than the standard search's output quality.
    static let quickSearch: EngineConfiguration = {
        var c = EngineConfiguration()
        c.basePool = 24
        c.perColorPool = 4
        c.refinementChains = 2
        c.baseRefinementSteps = 12
        c.perColorRefinementSteps = 2
        return c
    }()

    @Test("Every harmony × style × size 2…20 produces a well-formed palette", arguments: HarmonyMethod.allCases)
    func harmonyStyleSizeMatrix(harmony: HarmonyMethod) async throws {
        let seeds: [UInt64] = [3, 1_000_003, 0xDEAD_BEEF]
        var quick: [GenerationRequest] = []
        var standard: [GenerationRequest] = []
        for (s, style) in StyleProfile.allCases.enumerated() {
            for size in GenerationRequest.minimumSize...GenerationRequest.maximumSize {
                let request = GenerationRequest(size: size, harmony: harmony,
                                                customHarmony: CustomHarmony(anchorCount: 1 + size % 6, step: 55),
                                                style: style, seed: seeds[(size + s) % seeds.count])
                // Every size with the quick search; the standard engine at the
                // extremes and the middle, each with a different seed.
                quick.append(request)
                if [2, 7, 12, 20].contains(size) {
                    var r = request
                    r.seed &+= 17
                    standard.append(r)
                }
            }
        }
        let quickResults = try await generateAll(quick, generator: PaletteGenerator(configuration: Self.quickSearch))
        let standardResults = try await generateAll(standard, generator: generator)
        for (request, result) in zip(quick + standard, quickResults + standardResults) {
            expectWellFormed(result, for: request)
        }
        #expect(quickResults.count == quick.count && standardResults.count == standard.count && standard.count == 40)
    }

    @Test("Display P3 requests stay in P3 and actually use the wider gamut")
    func displayP3() throws {
        var outsideSRGB = 0, total = 0
        for seed in UInt64(0)..<16 {
            let request = GenerationRequest(size: 6, style: seed.isMultiple(of: 2) ? .vivid : .neon, gamut: .displayP3, seed: seed)
            let result = try generator.generate(request)
            expectWellFormed(result, for: request)
            outsideSRGB += result.colors.filter { !$0.isInGamut(.sRGB) }.count
            total += result.colors.count
        }
        print("GENERATOR P3 vivid/neon: \(outsideSRGB)/\(total) swatches outside sRGB")
        #expect(outsideSRGB > total / 10)
        // sRGB requests never do.
        let srgb = try generator.generate(GenerationRequest(size: 6, style: .neon, seed: 1))
        #expect(srgb.colors.allSatisfy { $0.isInGamut(.sRGB) && $0.authoredSpace == .sRGB })
    }

    @Test("Request sizes are clamped to 2…20 and out-of-range locks dropped")
    func sizeClamping() throws {
        let tiny = GenerationRequest(size: 0, locked: [5: .white], seed: 1)
        #expect(tiny.size == 2 && tiny.locked.isEmpty)
        let huge = GenerationRequest(size: 40, locked: [11: .black, 19: .white, 20: .white, -1: .white], seed: 1)
        #expect(huge.size == 20 && huge.locked.keys.sorted() == [11, 19])
        let roles = GenerationRequest(size: 3, roles: SemanticRole.defaultRoles(forSize: 8), seed: 1)
        #expect(roles.roles?.count == 3)
        #expect(try generator.generate(tiny).colors.count == 2)
        let hugeResult = try generator.generate(huge)
        #expect(hugeResult.colors.count == 20)
        #expect(hugeResult.colors[11] == .black && hugeResult.colors[19] == .white)
    }

    @Test("Conflicting multi-hue locks still produce a palette")
    func conflictingLocks() throws {
        let locked: [Int: ColorValue] = [0: hex("#E53935"), 2: hex("#43A047"), 4: hex("#1E88E5"), 5: hex("#FDD835")]
        for harmony in [HarmonyMethod.analogous, .monochromatic, .complementary, .automatic, .shades] {
            let request = GenerationRequest(size: 7, locked: locked, harmony: harmony, seed: 21)
            let result = try generator.generate(request)
            expectWellFormed(result, for: request)
        }
        // Every slot locked: output is exactly the locks.
        let all: [Int: ColorValue] = [0: .black, 1: .white, 2: hex("#FF0000")]
        let full = try generator.generate(GenerationRequest(size: 3, locked: all, seed: 1))
        #expect(full.colors == [.black, .white, hex("#FF0000")])
    }

    @Test("Extreme preferences and seed colors stay well-formed")
    func extremePreferences() throws {
        var rng = SeededGenerator(seed: 600)
        for trial in 0..<24 {
            var prefs = GenerationPreferences()
            prefs.temperature = rng.uniform(-1...1)
            prefs.chroma = [-1.0, 1.0, rng.uniform(-1...1)][trial % 3]
            prefs.contrast = [0.0, 1.0, rng.unit()][trial % 3]
            prefs.diversity = [1.0, 0.0, rng.unit()][trial % 3]
            let lo = rng.uniform(0...0.9)
            prefs.lightnessRange = lo...min(1, lo + rng.uniform(0.02...0.6))
            let seeds = (0..<rng.int(below: 4)).map { _ in rng.srgbColor() }
            let request = GenerationRequest(size: 3 + rng.int(below: 10), seedColors: seeds,
                                            style: StyleProfile.allCases[trial % StyleProfile.allCases.count],
                                            preferences: prefs, seed: UInt64(trial))
            expectWellFormed(try generator.generate(request), for: request)
        }
    }

    @Test("Chromatic swatches respect the requested lightness range")
    func lightnessRangePreference() throws {
        var outside: [String] = []
        var total = 0
        for style in StyleProfile.allCases {
            for seed in UInt64(0)..<4 {
                var request = GenerationRequest(size: 6, style: style, seed: seed)
                request.preferences.lightnessRange = 0.55...0.8
                let result = try generator.generate(request)
                for color in result.colors {
                    let lch = color.oklch
                    total += 1
                    // Intentional tinted neutrals / dark anchors (chroma ≤ 0.05) are
                    // exempt by design; see the report for the quality note.
                    if lch.c > 0.05 {
                        #expect(lch.l >= 0.55 - 1e-9 && lch.l <= 0.8 + 1e-9, "\(style) seed \(seed): \(color)")
                    } else if !(0.55...0.8).contains(lch.l) {
                        outside.append("\(style.rawValue):\(color.hex)")
                    }
                }
            }
        }
        print("GENERATOR lightnessRange 0.55…0.8: \(outside.count)/\(total) neutral swatches outside the range, e.g. \(outside.prefix(6))")
    }

    @Test("Seed colors steer the base hue")
    func seedColorsSteerHue() throws {
        var near = 0
        for seed in UInt64(0)..<12 {
            let request = GenerationRequest(size: 5, seedColors: [oklch(0.6, 0.15, 150)], harmony: .analogous, seed: seed)
            let result = try generator.generate(request)
            if ColorMath.hueDistance(result.diagnostics.baseHue, 150) < 20 { near += 1 }
        }
        #expect(near >= 10)
    }

    @Test("Cancellation throws CancellationError")
    func cancellation() throws {
        #expect(throws: CancellationError.self) {
            try generator.generate(GenerationRequest(size: 5, seed: 1), isCancelled: { true })
        }
        #expect(throws: CancellationError.self) {
            try generator.generate(GenerationRequest(size: 8, roles: SemanticRole.defaultRoles(forSize: 8), seed: 1), isCancelled: { true })
        }
        // Cancelling during refinement (after the candidate pool) also throws.
        let counter = CallCounter()
        #expect(throws: CancellationError.self) {
            try generator.generate(GenerationRequest(size: 5, seed: 1), isCancelled: { counter.increment() > 12 })
        }
        #expect(counter.count == 13)
        // A never-cancelled run polls but completes.
        let polls = CallCounter()
        _ = try generator.generate(GenerationRequest(size: 5, seed: 1), isCancelled: { _ = polls.increment(); return false })
        #expect(polls.count > 12)
    }

    @Test("Diagnostics explain the result")
    func diagnostics() throws {
        let result = try generator.generate(GenerationRequest(size: 5, harmony: .triadic, seed: 9))
        let d = result.diagnostics
        #expect(d.templateName == "Triadic")
        #expect((0..<360).contains(d.baseHue))
        #expect(d.candidatesEvaluated > 100)
        #expect(d.refinementSteps > 0)
        #expect(d.durationMilliseconds > 0)
        #expect(d.constraints.isEmpty)
        #expect(Set(d.terms.keys).isSuperset(of: [.harmony, .separation, .lightnessRhythm, .chromaBalance, .duplicates, .aesthetic]))
        #expect(d.terms[.semantic] == nil && d.terms[.novelty] == nil)
        #expect(d.debugDescription.contains("template=Triadic"))
        // The reported total is the weighted mean of the reported terms.
        let weighted = d.terms.values.reduce(0) { $0 + $1.score * $1.weight }
        let weights = d.terms.values.reduce(0) { $0 + $1.weight }
        #expect(abs(weighted / weights - d.total) < 1e-12)
    }
}

@Suite("Large palettes (13–20 colors)")
struct LargePaletteTests {
    let generator = PaletteGenerator()

    @Test("Sizes 13…20 are well formed, separated and deterministic", arguments: [StyleProfile.balanced, .pastel, .vivid, .dark])
    func largeSizes(style: StyleProfile) throws {
        for size in 13...GenerationRequest.maximumSize {
            let request = GenerationRequest(size: size, style: style, seed: UInt64(size) * 31)
            let a = try generator.generate(request)
            #expect(a.colors.count == size)
            #expect(a.colors.allSatisfy { $0.isFinite && $0.isInGamut(.sRGB) })
            #expect(try generator.generate(request).colors == a.colors)
            var minSep = Double.infinity
            for i in 0..<size { for j in (i + 1)..<size { minSep = min(minSep, a.colors[i].distance(to: a.colors[j])) } }
            #expect(minSep > 0.02, "near-duplicates at size \(size) (\(style)): min ΔEOK \(minSep)")
        }
    }

    @Test("Semantic mode above twelve colors uses role variants and still meets text contrast")
    func semanticLarge() throws {
        let roles = SemanticRole.defaultRoles(forSize: 20)
        #expect(roles.count == 20)
        #expect(Set(roles).count == SemanticRole.allCases.count)
        let result = try generator.generate(GenerationRequest(size: 20, roles: roles, seed: 9))
        #expect(result.colors.count == 20)
        let bg = try #require(roles.firstIndex(of: .background))
        let text = try #require(roles.firstIndex(of: .text))
        #expect(Contrast.ratio(result.colors[text], result.colors[bg]) >= 4.5)
    }
}
