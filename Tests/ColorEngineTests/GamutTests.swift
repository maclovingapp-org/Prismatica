import Foundation
import Testing
import ColorEngine

@Suite("Gamut mapping")
struct GamutMappingTests {
    static let samples = 3000

    @Test("Mapped colors are inside the target gamut", arguments: RGBSpace.allCases)
    func mappedColorsInGamut(space: RGBSpace) {
        var rng = SeededGenerator(seed: 100)
        for _ in 0..<Self.samples {
            let color = rng.wideOKLCH(l: 0...1, maxChroma: 0.45)
            let mapped = color.mapped(to: space)
            #expect(mapped.isInGamut(space), "\(color.oklch) → \(mapped.oklch)")
            #expect(mapped.isFinite)
            #expect(mapped.alpha == color.alpha)
            #expect(mapped.authoredSpace == color.authoredSpace)
        }
    }

    @Test("Lightness and hue are preserved (within one JND of the chroma-reduced color)")
    func lightnessAndHuePreserved() {
        var rng = SeededGenerator(seed: 101)
        var hueErrors: [Double] = []
        var lightnessErrors: [Double] = []
        var tested = 0
        while tested < Self.samples {
            let color = rng.wideOKLCH(l: 0.05...0.95, maxChroma: 0.4)
            guard !color.isInGamut(.sRGB) else { continue }
            tested += 1
            let mapped = color.mapped(to: .sRGB)
            let m = mapped.oklch, o = color.oklch
            // The algorithm stops once the clipped color is within ΔEOK 0.02
            // of the constant-L/h reduced color, so L can move at most that much.
            lightnessErrors.append(abs(m.l - o.l))
            #expect(abs(m.l - o.l) <= GamutMapper.justNoticeableDifference + 1e-9)
            guard m.c > 0.05 else { continue }
            let error = ColorMath.hueDistance(m.h, o.h)
            hueErrors.append(error)
            // The same JND bounds the hue drift: at most asin(0.02 / C).
            let bound = asin(min(1, (GamutMapper.justNoticeableDifference + 1e-6) / m.c)) * 180 / .pi
            #expect(error <= bound + 1e-6, "hue drift \(error)° for \(o) → \(m)")
        }
        let meanHue = Stats.mean(hueErrors), meanL = Stats.mean(lightnessErrors)
        print(String(format: "GAMUT sRGB mapping: mean |ΔL| %.4f, mean |Δh| %.2f°, p95 |Δh| %.2f° over %d chromatic results",
                     meanL, meanHue, Stats.percentile(hueErrors, 0.95), hueErrors.count))
        // These inputs reach C = 0.4, far outside sRGB; the per-color JND
        // bound above is the real guarantee, the means guard against drift.
        #expect(meanL < 0.01)
        #expect(meanHue < 5)
    }

    @Test("CSS mapping beats naive channel clamping on hue for saturated P3 colors")
    func mappingBeatsClamping() {
        var rng = SeededGenerator(seed: 102)
        var mappedErrors: [Double] = []
        var clampedErrors: [Double] = []
        while mappedErrors.count < 1500 {
            // Saturated P3 colors: at least one channel at 0 and one at 1.
            var channels = [rng.unit(), 0.0, 1.0]
            for i in stride(from: 2, to: 0, by: -1) { channels.swapAt(i, rng.int(below: i + 1)) }
            let p3 = ColorValue(rgb: RGB(r: channels[0], g: channels[1], b: channels[2]), space: .displayP3)
            guard !p3.isInGamut(.sRGB) else { continue }
            let mapped = p3.mapped(to: .sRGB)
            let clamped = ColorValue(rgb: p3.srgb.clamped, space: .sRGB)
            guard mapped.oklch.c > 0.05, clamped.oklch.c > 0.05 else { continue }
            mappedErrors.append(hueError(mapped, p3))
            clampedErrors.append(hueError(clamped, p3))
        }
        let meanMapped = Stats.mean(mappedErrors), meanClamped = Stats.mean(clampedErrors)
        let maxMapped = mappedErrors.max() ?? 0, maxClamped = clampedErrors.max() ?? 0
        print(String(format: "GAMUT P3→sRGB hue error: mapped mean %.2f° max %.2f°; clamped mean %.2f° max %.2f°",
                     meanMapped, maxMapped, meanClamped, maxClamped))
        let wins = zip(mappedErrors, clampedErrors).filter { $0 <= $1 + 1e-9 }.count
        print("GAMUT mapping has lower or equal hue error than clamping for \(wins)/\(mappedErrors.count) colors")
        #expect(meanMapped < meanClamped * 0.75)
        #expect(maxMapped < maxClamped)
        #expect(Double(wins) / Double(mappedErrors.count) > 0.85)

        // A concrete, well-known case: P3 pure green clamps to a yellower sRGB green.
        let p3Green = ColorValue(rgb: RGB(r: 0, g: 1, b: 0), space: .displayP3)
        let clampedGreen = ColorValue(rgb: p3Green.srgb.clamped)
        #expect(hueError(p3Green.mapped(to: .sRGB), p3Green) < hueError(clampedGreen, p3Green))
    }

    @Test("Mapping is the identity on in-gamut colors and idempotent otherwise")
    func idempotent() {
        var rng = SeededGenerator(seed: 103)
        for _ in 0..<Self.samples {
            let inGamut = rng.srgbColor()
            #expect(inGamut.mapped(to: .sRGB) == inGamut)
            #expect(inGamut.mapped(to: .displayP3) == inGamut)
            let wild = rng.wideOKLCH(maxChroma: 0.4)
            for space in RGBSpace.allCases {
                let once = wild.mapped(to: space)
                #expect(once.mapped(to: space) == once)
            }
        }
    }

    @Test("Lightness extremes map to white and black")
    func extremes() {
        #expect(oklch(1.2, 0.2, 40).mapped(to: .sRGB).hex == "#FFFFFF")
        #expect(oklch(1.0, 0.3, 140).mapped(to: .displayP3).displayP3MappedRGB.maxDifference(RGB(r: 1, g: 1, b: 1)) < 1e-9)
        #expect(oklch(0, 0.2, 40).mapped(to: .sRGB).hex == "#000000")
        #expect(oklch(-0.1, 0.2, 40).mapped(to: .sRGB).hex == "#000000")
    }
}

@Suite("Strict chroma reduction and the gamut boundary table")
struct GamutBoundaryTests {
    @Test("strictlyReduceChroma keeps L and h exactly and returns the most chromatic in-gamut color", arguments: RGBSpace.allCases)
    func strictReduction(space: RGBSpace) {
        var rng = SeededGenerator(seed: 110)
        var reduced = 0
        for _ in 0..<3000 {
            let color = rng.wideOKLCH(l: 0.01...0.99, maxChroma: 0.45)
            let out = GamutMapper.strictlyReduceChroma(color, to: space)
            #expect(out.isInGamut(space))
            let o = color.oklch, r = out.oklch
            #expect(abs(r.l - o.l) < 1e-12, "L changed \(o.l) → \(r.l)")
            #expect(r.c <= o.c + 1e-12)
            if r.c > 1e-3 {
                #expect(ColorMath.hueDistance(r.h, o.h) < 1e-9, "h changed \(o.h) → \(r.h)")
            }
            if color.isInGamut(space) {
                #expect(out == color)
            } else if o.c > r.c + 1e-4 {
                reduced += 1
                // Maximal: a little more chroma leaves the gamut.
                #expect(!oklch(r.l, r.c + 1e-4, r.h).isInGamut(space, epsilon: 0))
            }
        }
        #expect(reduced > 1000)
    }

    @Test("maxChroma table lookups, after strictlyReduceChroma, are always in gamut", arguments: RGBSpace.allCases)
    func tableLookupsInGamut(space: RGBSpace) {
        GamutBoundary.warmUp()
        var rng = SeededGenerator(seed: 111)
        var overshoots = 0
        var gaps: [Double] = []
        let n = 4000
        for i in 0..<n {
            // Half random, half on the table's own grid lines (worst case for bilinear corners).
            let l = i.isMultiple(of: 2) ? rng.uniform(0...1) : Double(rng.int(below: 101)) / 100
            let h = i.isMultiple(of: 2) ? rng.uniform(0...360) : Double(rng.int(below: 180)) * 2
            let table = GamutBoundary.maxChroma(l: l, h: h, space: space)
            let exact = GamutBoundary.exactMaxChroma(l: l, h: h, space: space)
            #expect(table >= 0 && table.isFinite)
            if table > exact + 1e-6 { overshoots += 1 }
            gaps.append(exact - table)
            let color = GamutMapper.strictlyReduceChroma(oklch(l, table, h), to: space)
            #expect(color.isInGamut(space))
            #expect(abs(color.oklch.l - ColorMath.clamp01(l)) < 1e-12)
        }
        print(String(format: "GAMUT %@ table: %d/%d lookups exceed exact limit; mean conservatism %.4f, max %.4f",
                     space.rawValue, overshoots, n, Stats.mean(gaps), gaps.max() ?? 0))
        // The table is conservative almost everywhere and never far from the truth.
        #expect(Double(overshoots) / Double(n) < 0.05)
        #expect((gaps.max() ?? 0) < 0.08)
        #expect(Stats.mean(gaps) < 0.01)
    }

    @Test("Exact max chroma: zero at the lightness extremes, P3 ⊇ sRGB")
    func exactMaxChroma() {
        for h in stride(from: 0.0, to: 360, by: 15) {
            #expect(GamutBoundary.exactMaxChroma(l: 0, h: h, space: .sRGB) == 0)
            #expect(GamutBoundary.exactMaxChroma(l: 1, h: h, space: .displayP3) == 0)
            for l in stride(from: 0.05, to: 1, by: 0.05) {
                let s = GamutBoundary.exactMaxChroma(l: l, h: h, space: .sRGB)
                let p = GamutBoundary.exactMaxChroma(l: l, h: h, space: .displayP3)
                #expect(p >= s - 1e-7)
                #expect(oklch(l, s, h).isInGamut(.sRGB, epsilon: 0))
            }
        }
        // sRGB red sits on the boundary: its max chroma at its own L/h is its chroma.
        let red = hex("#FF0000").oklch
        #expect(abs(GamutBoundary.exactMaxChroma(l: red.l, h: red.h, space: .sRGB) - red.c) < 1e-4)
    }
}
