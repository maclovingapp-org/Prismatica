import Foundation
import Testing
import ColorEngine

// Shared helpers for the ColorEngine suites. Everything here is deterministic:
// randomized tests draw from `SeededGenerator` with fixed seeds so a failure
// always reproduces.

/// Parses a hex literal used in fixtures; fixtures are trusted, so a typo is a
/// programming error in the test itself.
func hex(_ string: String) -> ColorValue {
    guard let color = ColorValue(hex: string) else {
        preconditionFailure("Invalid hex fixture \(string)")
    }
    return color
}

func palette(_ hexes: [String]) -> [ColorValue] { hexes.map(hex) }

func oklch(_ l: Double, _ c: Double, _ h: Double) -> ColorValue {
    ColorValue(oklch: OKLCH(l: l, c: c, h: h))
}

extension SeededGenerator {
    /// Uniform gamma-encoded RGB in the unit cube.
    mutating func rgb() -> RGB { RGB(r: unit(), g: unit(), b: unit()) }

    /// Random OKLCH color that may lie far outside every RGB gamut.
    mutating func wideOKLCH(l: ClosedRange<Double> = 0.02...0.98, maxChroma: Double = 0.4) -> ColorValue {
        oklch(uniform(l), uniform(0...maxChroma), uniform(0...359.999))
    }

    mutating func srgbColor() -> ColorValue { ColorValue(rgb: rgb(), space: .sRGB) }
}

extension RGB {
    var isFiniteRGB: Bool { r.isFinite && g.isFinite && b.isFinite }

    func maxDifference(_ other: RGB) -> Double {
        max(abs(r - other.r), abs(g - other.g), abs(b - other.b))
    }
}

extension ColorValue {
    /// Every derived representation is finite (no NaN / infinity leaks).
    var allRepresentationsFinite: Bool {
        let lch = oklch
        let xyz = self.xyz
        let lab = ColorSpaces.cieLab(from: self)
        return isFinite && lch.l.isFinite && lch.c.isFinite && lch.h.isFinite
            && srgb.isFiniteRGB && displayP3.isFiniteRGB
            && srgbMappedRGB.isFiniteRGB && displayP3MappedRGB.isFiniteRGB
            && xyz.x.isFinite && xyz.y.isFinite && xyz.z.isFinite
            && lab.l.isFinite && lab.a.isFinite && lab.b.isFinite
            && hsl.h.isFinite && hsl.s.isFinite && hsl.l.isFinite
            && hsv.h.isFinite && hsv.s.isFinite && hsv.v.isFinite
    }
}

enum Stats {
    static func mean(_ values: [Double]) -> Double {
        values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }

    static func median(_ values: [Double]) -> Double { percentile(values, 0.5) }

    /// Nearest-rank percentile.
    static func percentile(_ values: [Double], _ p: Double) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let rank = Int((p * Double(sorted.count)).rounded(.up))
        return sorted[min(sorted.count - 1, max(0, rank - 1))]
    }

    static func minimumPairwiseDistance(_ colors: [ColorValue]) -> Double {
        var best = Double.infinity
        for i in colors.indices {
            for j in colors.indices where j > i {
                best = min(best, colors[i].distance(to: colors[j]))
            }
        }
        return best
    }

    /// Largest angular distance of any chromatic hue from the chroma-weighted
    /// circular mean hue (0 when fewer than two chromatic colors).
    static func hueSpread(_ colors: [ColorValue], minimumChroma: Double = 0.03) -> Double {
        let chromatic = colors.map(\.oklch).filter { $0.c >= minimumChroma }
        guard chromatic.count >= 2,
              let center = ColorMath.circularMean(chromatic.map(\.h), weights: chromatic.map(\.c)) else { return 0 }
        return chromatic.map { ColorMath.hueDistance($0.h, center) }.max() ?? 0
    }
}

/// Hue difference that ignores hue when either color is effectively achromatic.
func hueError(_ a: ColorValue, _ b: ColorValue) -> Double {
    ColorMath.hueDistance(a.oklch.h, b.oklch.h)
}

/// Thread-safe call counter for cancellation callbacks (`isCancelled` is a
/// `@Sendable` closure).
final class CallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func increment() -> Int {
        lock.lock(); defer { lock.unlock() }
        value += 1
        return value
    }

    var count: Int {
        lock.lock(); defer { lock.unlock() }
        return value
    }
}

enum Env {
    static func flag(_ name: String) -> Bool {
        ProcessInfo.processInfo.environment[name] == "1"
    }
}

/// Generates many palettes concurrently (results in request order). Each
/// generation is independent and deterministic, so parallelism only saves time.
func generateAll(_ requests: [GenerationRequest],
                 generator: PaletteGenerator = PaletteGenerator()) async throws -> [GenerationResult] {
    try await withThrowingTaskGroup(of: (Int, GenerationResult).self) { group in
        for (i, request) in requests.enumerated() {
            group.addTask { (i, try generator.generate(request)) }
        }
        var out = [GenerationResult?](repeating: nil, count: requests.count)
        for try await (i, result) in group { out[i] = result }
        return out.compactMap { $0 }
    }
}
