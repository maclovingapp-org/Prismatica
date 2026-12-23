import Foundation
import Testing
import ColorEngine

@Suite("Seeded randomness")
struct RandomTests {
    // GOLDEN: these literals pin the exact bit streams. Every palette,
    // extraction and golden test depends on them; a change here means every
    // user's saved seeds produce different palettes.

    @Test("SeededGenerator(seed: 42) first 8 outputs are pinned")
    func xoshiroGolden() {
        var g = SeededGenerator(seed: 42)
        let expected: [UInt64] = [
            0x1578_0B2E_0C2E_C716, 0x6104_D986_6D11_3A7E, 0xAE17_5332_39E4_99A1, 0xECB8_AD47_03B3_60A1,
            0xFDE6_DC7F_E2EC_5E64, 0xC50D_A531_0179_5238, 0xB821_5485_5A65_DDB2, 0xD99A_2743_EBE6_0087,
        ]
        #expect((0..<8).map { _ in g.next() } == expected)
    }

    @Test("SplitMix64 matches the reference outputs")
    func splitMixGolden() {
        // Seed 0 values are the published reference outputs of Vigna's splitmix64.c.
        var zero = SplitMix64(state: 0)
        #expect((0..<4).map { _ in zero.next() } == [
            0xE220_A839_7B1D_CDAF, 0x6E78_9E6A_A1B9_65F4, 0x06C4_5D18_8009_454F, 0xF88B_B8A8_724C_81EC,
        ])
        var fortyTwo = SplitMix64(state: 42)
        #expect((0..<4).map { _ in fortyTwo.next() } == [
            0xBDD7_3226_2FEB_6E95, 0x28EF_E333_B266_F103, 0x4752_6757_130F_9F52, 0x581C_E1FF_0E4A_E394,
        ])
    }

    @Test("Derived streams are pinned and independent")
    func streamGolden() {
        var s = SeededGenerator(seed: 42, stream: 3)
        #expect((0..<4).map { _ in s.next() } == [
            0x3671_1584_F629_BD97, 0x64AF_08AB_25A0_E155, 0xE0DC_DC9A_E260_5A30, 0x4EC2_75F5_2DCA_4D12,
        ])
        var streams = Set<UInt64>()
        for stream in UInt64(0)..<64 {
            var g = SeededGenerator(seed: 42, stream: stream)
            streams.insert(g.next())
        }
        #expect(streams.count == 64)
    }

    @Test("Same seed, same sequence; different seeds diverge")
    func determinism() {
        var a = SeededGenerator(seed: 12345), b = SeededGenerator(seed: 12345), c = SeededGenerator(seed: 12346)
        var differ = 0
        for _ in 0..<1000 {
            let x = a.next()
            #expect(x == b.next())
            if x != c.next() { differ += 1 }
        }
        #expect(differ == 1000)
    }

    @Test("unit() is in [0, 1) and uniform")
    func unitRange() {
        var g = SeededGenerator(seed: 1)
        var buckets = [Int](repeating: 0, count: 10)
        var sum = 0.0
        let n = 100_000
        for _ in 0..<n {
            let u = g.unit()
            #expect(u >= 0 && u < 1)
            sum += u
            buckets[min(9, Int(u * 10))] += 1
        }
        #expect(abs(sum / Double(n) - 0.5) < 0.005)
        // χ² with 9 degrees of freedom; 27.9 is the 0.1 % critical value.
        let expected = Double(n) / 10
        let chi2 = buckets.reduce(0.0) { $0 + pow(Double($1) - expected, 2) / expected }
        #expect(chi2 < 27.9, "χ² = \(chi2)")
    }

    @Test("int(below:) stays in bounds and covers every value", arguments: [1, 2, 3, 7, 10, 64, 1000])
    func intBelow(bound: Int) {
        var g = SeededGenerator(seed: UInt64(bound))
        var seen = Set<Int>()
        for _ in 0..<max(2000, bound * 20) {
            let v = g.int(below: bound)
            #expect(v >= 0 && v < bound)
            seen.insert(v)
        }
        #expect(seen.count == bound)
    }

    @Test("int(below:) handles huge bounds")
    func intBelowHuge() {
        var g = SeededGenerator(seed: 2)
        for _ in 0..<1000 {
            let v = g.int(below: Int.max)
            #expect(v >= 0 && v < Int.max)
        }
    }

    @Test("uniform, gaussian, chance and weightedIndex behave")
    func distributions() {
        var g = SeededGenerator(seed: 3)
        let n = 50_000
        var gaussians: [Double] = []
        var hits = 0
        var weighted = [Int](repeating: 0, count: 4)
        for _ in 0..<n {
            let u = g.uniform(-2...5)
            #expect(u >= -2 && u <= 5)
            gaussians.append(g.gaussian(mean: 10, deviation: 2))
            if g.chance(0.3) { hits += 1 }
            weighted[g.weightedIndex([1, 0, 3, 0])] += 1
        }
        let mean = Stats.mean(gaussians)
        let sd = (gaussians.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(n)).squareRoot()
        #expect(abs(mean - 10) < 0.05)
        #expect(abs(sd - 2) < 0.05)
        #expect(abs(Double(hits) / Double(n) - 0.3) < 0.01)
        #expect(weighted[1] == 0 && weighted[3] == 0)
        #expect(abs(Double(weighted[2]) / Double(weighted[0]) - 3) < 0.15)
        // All-zero weights fall back to a uniform index.
        for _ in 0..<100 {
            let i = g.weightedIndex([0, 0, 0])
            #expect(i >= 0 && i < 3)
        }
        #expect(g.chance(0) == false)
        #expect(g.chance(1) == true)
    }

    @Test("Stable FNV-1a hashes are pinned")
    func stableHash() {
        // "", "a" and "foobar" are the official FNV-1a 64-bit test vectors.
        #expect(StableHash.fnv1a("") == 0xCBF2_9CE4_8422_2325)
        #expect(StableHash.fnv1a("a") == 0xAF63_DC4C_8601_EC8C)
        #expect(StableHash.fnv1a("foobar") == 0x8594_4171_F739_67E8)
        #expect(StableHash.fnv1a("ocean") == 0x2EE6_BF01_71B8_65D1)
        #expect(StableHash.fnv1a("Prismatica") == 0xE53D_1385_2D9D_330E)
        #expect(StableHash.combine(1, 2) == 0xF893_A2EE_FB32_555E)
        #expect(StableHash.combine(42, 7) == 0xCBBD_05C7_DE73_A889)
        #expect(StableHash.combine(1, 2) != StableHash.combine(2, 1))
    }
}

@Suite("R_d quasi-random sequence")
struct QuasiRandomTests {
    @Test("Points are in [0,1)^d and deterministic for a given offset seed", arguments: [1, 2, 3, 4])
    func rangeAndDeterminism(dimensions: Int) {
        var g1 = SeededGenerator(seed: 9), g2 = SeededGenerator(seed: 9)
        var a = QuasiRandomSequence(dimensions: dimensions, offsetFrom: &g1)
        var b = QuasiRandomSequence(dimensions: dimensions, offsetFrom: &g2)
        for _ in 0..<2000 {
            let p = a.next()
            #expect(p.count == dimensions)
            #expect(p.allSatisfy { $0 >= 0 && $0 < 1 })
            #expect(p == b.next())
        }
        // The offset consumes exactly `dimensions` draws from the generator.
        var reference = SeededGenerator(seed: 9)
        for _ in 0..<dimensions { _ = reference.next() }
        #expect(g1.next() == reference.next())
    }

    @Test("1-D R_d is the golden-ratio sequence")
    func goldenRatio() {
        var g = SeededGenerator(seed: 1)
        var seq = QuasiRandomSequence(dimensions: 1, offsetFrom: &g)
        let x1 = seq.next()[0], x2 = seq.next()[0]
        let step = (x2 - x1 + 1).truncatingRemainder(dividingBy: 1)
        #expect(abs(step - (5.0.squareRoot() - 1) / 2) < 1e-12)
    }

    /// Largest deviation between the empirical and uniform measure over
    /// origin-anchored boxes on a grid (a cheap star-discrepancy estimate).
    static func discrepancy(_ points: [[Double]], grid: Int = 16) -> Double {
        var worst = 0.0
        for i in 1...grid {
            for j in 1...grid {
                let x = Double(i) / Double(grid), y = Double(j) / Double(grid)
                let inside = points.filter { $0[0] < x && $0[1] < y }.count
                worst = max(worst, abs(Double(inside) / Double(points.count) - x * y))
            }
        }
        return worst
    }

    @Test("2-D coverage: every cell is hit and discrepancy beats independent random draws")
    func coverageAndDiscrepancy() {
        var g = SeededGenerator(seed: 4)
        var seq = QuasiRandomSequence(dimensions: 2, offsetFrom: &g)
        let n = 512
        let quasi = (0..<n).map { _ in seq.next() }
        var random = SeededGenerator(seed: 5)
        let pseudo = (0..<n).map { _ in [random.unit(), random.unit()] }

        var cells = [Int](repeating: 0, count: 64)
        for p in quasi { cells[Int(p[0] * 8) * 8 + Int(p[1] * 8)] += 1 }
        // 8 points per cell on average; R2 keeps every cell close to that.
        #expect(cells.min() ?? 0 >= 4)
        #expect(cells.max() ?? 0 <= 12)

        let dq = Self.discrepancy(quasi), dr = Self.discrepancy(pseudo)
        print(String(format: "RANDOM R2 discrepancy %.4f vs pseudo-random %.4f (n=%d)", dq, dr, n))
        #expect(dq < 0.02)
        #expect(dq < dr)
    }
}
