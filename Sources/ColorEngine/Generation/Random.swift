import Foundation

/// Platform-stable, seedable pseudo-random number generator.
///
/// xoshiro256** (Blackman & Vigna, https://prng.di.unimi.it/) seeded through
/// SplitMix64. Only fixed-width integer arithmetic is used, so a given seed
/// yields identical sequences on every Mac and every Swift version; golden
/// tests pin the first outputs. `SystemRandomNumberGenerator` is never used by
/// the engine.
public struct SeededGenerator: RandomNumberGenerator, Sendable {
    private var s0: UInt64
    private var s1: UInt64
    private var s2: UInt64
    private var s3: UInt64

    public init(seed: UInt64) {
        var sm = SplitMix64(state: seed)
        s0 = sm.next(); s1 = sm.next(); s2 = sm.next(); s3 = sm.next()
    }

    /// Derives an independent stream for a sub-task (e.g. one refinement chain).
    public init(seed: UInt64, stream: UInt64) {
        self.init(seed: seed ^ (stream &* 0x9E37_79B9_7F4A_7C15) &+ stream)
    }

    public mutating func next() -> UInt64 {
        let result = rotl(s1 &* 5, 7) &* 9
        let t = s1 << 17
        s2 ^= s0
        s3 ^= s1
        s1 ^= s2
        s0 ^= s3
        s2 ^= t
        s3 = rotl(s3, 45)
        return result
    }

    @inline(__always)
    private func rotl(_ x: UInt64, _ k: UInt64) -> UInt64 { (x << k) | (x >> (64 - k)) }

    /// Uniform double in [0, 1) built from the top 53 bits (platform-stable,
    /// unlike `Double.random(in:using:)` whose algorithm is unspecified).
    public mutating func unit() -> Double {
        Double(next() >> 11) * 0x1.0p-53
    }

    public mutating func uniform(_ range: ClosedRange<Double>) -> Double {
        range.lowerBound + (range.upperBound - range.lowerBound) * unit()
    }

    /// Integer in 0..<upperBound using Lemire's nearly-divisionless method is
    /// overkill here; modulo bias is negligible for the tiny bounds we use,
    /// but we reject to keep the distribution exact and stable.
    public mutating func int(below upperBound: Int) -> Int {
        precondition(upperBound > 0)
        let bound = UInt64(upperBound)
        let limit = UInt64.max - UInt64.max % bound
        var x = next()
        while x >= limit { x = next() }
        return Int(x % bound)
    }

    /// Approximately normal sample (sum of four uniforms, platform-stable).
    public mutating func gaussian(mean: Double = 0, deviation: Double = 1) -> Double {
        let sum = unit() + unit() + unit() + unit() - 2
        return mean + deviation * sum * 1.7320508075688772 // scale variance 1/3 → 1
    }

    public mutating func chance(_ probability: Double) -> Bool { unit() < probability }

    /// Picks an index according to non-negative weights.
    public mutating func weightedIndex(_ weights: [Double]) -> Int {
        let total = weights.reduce(0, +)
        guard total > 0 else { return int(below: max(1, weights.count)) }
        var r = unit() * total
        for (i, w) in weights.enumerated() {
            r -= w
            if r < 0 { return i }
        }
        return weights.count - 1
    }
}

public struct SplitMix64: Sendable {
    public var state: UInt64
    public init(state: UInt64) { self.state = state }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Martin Roberts' R_d additive recurrence ("The Unreasonable Effectiveness of
/// Quasirandom Sequences", 2018). Produces well-spread points in [0,1)^d that
/// cover the candidate space far more evenly than independent random draws,
/// so a small candidate pool explores base hue, lightness and chroma
/// envelopes without clumping.
public struct QuasiRandomSequence: Sendable {
    public let dimensions: Int
    private let alphas: [Double]
    private var offsets: [Double]
    private var index: Int = 0

    public init(dimensions: Int, offsetFrom generator: inout SeededGenerator) {
        self.dimensions = dimensions
        // φ_d is the unique positive root of x^(d+1) = x + 1.
        var phi = 2.0
        for _ in 0..<32 { phi = pow(1 + phi, 1.0 / Double(dimensions + 1)) }
        alphas = (1...dimensions).map { (1 / pow(phi, Double($0))).truncatingRemainder(dividingBy: 1) }
        offsets = (0..<dimensions).map { _ in generator.unit() }
    }

    public mutating func next() -> [Double] {
        index += 1
        return (0..<dimensions).map { d in
            (offsets[d] + alphas[d] * Double(index)).truncatingRemainder(dividingBy: 1)
        }
    }
}

/// Stable 64-bit hashing for strings (FNV-1a), used to turn user-entered seed
/// phrases into numeric seeds identically across launches. Swift's `Hasher`
/// is randomly seeded per process and must not be used for this.
public enum StableHash {
    public static func fnv1a(_ string: String) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01B3
        }
        return hash
    }

    public static func combine(_ a: UInt64, _ b: UInt64) -> UInt64 {
        var sm = SplitMix64(state: a ^ (b &* 0x9E37_79B9_7F4A_7C15))
        return sm.next()
    }
}
