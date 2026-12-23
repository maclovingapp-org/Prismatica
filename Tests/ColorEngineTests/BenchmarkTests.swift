import Foundation
import Testing
import ColorEngine

/// Wall-clock benchmarks with generous ceilings. They print their numbers so
/// regressions are visible; run in release for representative figures:
///
///     swift test -c release --scratch-path .build-enginetests --filter BenchmarkTests
///
/// The suite is serialized so benchmarks do not compete with each other
/// (other suites may still run concurrently in a full run, so debug numbers
/// are pessimistic).
@Suite("Benchmarks", .serialized)
struct BenchmarkTests {
    #if DEBUG
    static let runs = 15
    static let mode = "debug"
    /// -Onone code is several times slower, and in a full debug run the
    /// other suites saturate the CPU, so debug ceilings are scaled up. The
    /// base ceilings (e.g. 5-color median < 100 ms) apply in release.
    static let ceilingScale = 3.0
    #else
    static let runs = 50
    static let mode = "release"
    static let ceilingScale = 1.0
    #endif

    struct Measurement {
        let median: Double
        let p95: Double
    }

    static func milliseconds(_ d: Duration) -> Double {
        Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15
    }

    /// Warms up (tables, caches, first-call costs), then times `runs` calls.
    static func measure(_ name: String, warmUp: Int = 3, _ body: () throws -> Void) rethrows -> Measurement {
        GamutBoundary.warmUp()
        for _ in 0..<warmUp { try body() }
        let clock = ContinuousClock()
        var samples: [Double] = []
        for _ in 0..<runs {
            let start = clock.now
            try body()
            samples.append(milliseconds(clock.now - start))
        }
        let m = Measurement(median: Stats.median(samples), p95: Stats.percentile(samples, 0.95))
        print(String(format: "BENCHMARK %@: median %.2f ms, p95 %.2f ms (%d runs, %@)",
                     name, m.median, m.p95, runs, mode))
        return m
    }

    let generator = PaletteGenerator()

    @Test("generate-5")
    func generate5() throws {
        var seed: UInt64 = 0
        let m = try Self.measure("generate-5") {
            seed += 1
            _ = try generator.generate(GenerationRequest(size: 5, seed: seed))
        }
        #expect(m.median < 100 * Self.ceilingScale)
        #expect(m.p95 < 250 * Self.ceilingScale)
    }

    @Test("generate-12")
    func generate12() throws {
        var seed: UInt64 = 0
        let m = try Self.measure("generate-12") {
            seed += 1
            _ = try generator.generate(GenerationRequest(size: 12, seed: seed))
        }
        #expect(m.median < 250 * Self.ceilingScale)
        #expect(m.p95 < 500 * Self.ceilingScale)
    }

    @Test("generate-20")
    func generate20() throws {
        var seed: UInt64 = 0
        let m = try Self.measure("generate-20") {
            seed += 1
            _ = try generator.generate(GenerationRequest(size: 20, seed: seed))
        }
        #expect(m.median < 250 * Self.ceilingScale)
        #expect(m.p95 < 500 * Self.ceilingScale)
    }

    @Test("generate-semantic-8")
    func generateSemantic8() throws {
        var seed: UInt64 = 0
        let roles = SemanticRole.defaultRoles(forSize: 8)
        let m = try Self.measure("generate-semantic-8") {
            seed += 1
            _ = try generator.generate(GenerationRequest(size: 8, roles: roles, seed: seed))
        }
        #expect(m.median < 300 * Self.ceilingScale)
        #expect(m.p95 < 600 * Self.ceilingScale)
    }

    @Test("generate-locked-5")
    func generateLocked5() throws {
        var seed: UInt64 = 0
        let locked: [Int: ColorValue] = [0: hex("#1E88E5"), 3: hex("#FFC107")]
        let m = try Self.measure("generate-locked-5") {
            seed += 1
            _ = try generator.generate(GenerationRequest(size: 5, locked: locked, seed: seed))
        }
        #expect(m.median < 100 * Self.ceilingScale)
        #expect(m.p95 < 250 * Self.ceilingScale)
    }

    @Test("extract-40k")
    func extract40k() throws {
        // A 200×200 "image": smooth two-axis gradient plus accent blocks.
        var rng = SeededGenerator(seed: 900)
        var samples: [PixelSample] = []
        samples.reserveCapacity(40_000)
        for y in 0..<200 {
            for x in 0..<200 {
                let fx = Double(x) / 199, fy = Double(y) / 199
                var color = oklch(0.3 + 0.6 * fy, 0.04 + 0.1 * fx, 200 + 120 * fx)
                if (x / 40 + y / 40).isMultiple(of: 5) { color = oklch(0.65, 0.2, 30) }
                let lab = OKLab(l: color.lab.l + rng.uniform(-0.01...0.01), a: color.lab.a, b: color.lab.b)
                samples.append(PixelSample(lab: lab, weight: 1, x: fx, y: fy))
            }
        }
        var options = ExtractionOptions()
        options.count = 6
        let m = try Self.measure("extract-40k") {
            let result = try ColorExtractor.extract(samples: samples, options: options)
            precondition(result.colors.count == 6)
        }
        #expect(m.median < 500 * Self.ceilingScale)
        #expect(m.p95 < 1000 * Self.ceilingScale)
    }
}
