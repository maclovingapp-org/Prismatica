import Foundation

/// RGB working spaces the engine can target. Both use the sRGB transfer curve
/// and a D65 white point; they differ in primaries.
public enum RGBSpace: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case sRGB
    case displayP3

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .sRGB: "sRGB"
        case .displayP3: "Display P3"
        }
    }
}

/// Gamma-encoded RGB components. Values may lie outside 0…1 for colors that
/// are outside the space's gamut ("extended range").
public struct RGB: Hashable, Sendable, Codable {
    public var r: Double
    public var g: Double
    public var b: Double

    public init(r: Double, g: Double, b: Double) {
        self.r = r; self.g = g; self.b = b
    }

    public var clamped: RGB {
        RGB(r: ColorMath.clamp01(r), g: ColorMath.clamp01(g), b: ColorMath.clamp01(b))
    }

    /// True when every channel lies in 0…1 within `epsilon`.
    public func isInUnitCube(epsilon: Double = 1e-6) -> Bool {
        r >= -epsilon && r <= 1 + epsilon && g >= -epsilon && g <= 1 + epsilon && b >= -epsilon && b <= 1 + epsilon
    }

    var isFinite: Bool { r.isFinite && g.isFinite && b.isFinite }

    /// 8-bit integer channels from clamped values.
    public var bytes: (UInt8, UInt8, UInt8) {
        let c = clamped
        return (UInt8((c.r * 255).rounded()), UInt8((c.g * 255).rounded()), UInt8((c.b * 255).rounded()))
    }
}

public struct XYZ: Hashable, Sendable, Codable {
    public var x: Double
    public var y: Double
    public var z: Double
    public init(x: Double, y: Double, z: Double) { self.x = x; self.y = y; self.z = z }
}

/// OKLab: L in 0…1, a/b roughly ±0.4.
public struct OKLab: Hashable, Sendable, Codable {
    public var l: Double
    public var a: Double
    public var b: Double

    public init(l: Double, a: Double, b: Double) {
        self.l = l; self.a = a; self.b = b
    }

    /// ΔEOK: Euclidean distance in OKLab (CSS Color 4 § 14.2). Typical
    /// just-noticeable difference is ≈ 0.02.
    @inline(__always)
    public func distance(to other: OKLab) -> Double {
        let dl = l - other.l, da = a - other.a, db = b - other.b
        return (dl * dl + da * da + db * db).squareRoot()
    }

    public var lch: OKLCH {
        let c = (a * a + b * b).squareRoot()
        var h = atan2(b, a) * 180 / .pi
        if h < 0 { h += 360 }
        return OKLCH(l: l, c: c, h: c < OKLCH.achromaticThreshold ? 0 : h)
    }

    /// Far beyond any real color. Imported files can state numbers that overflow in the conversions, and
    /// infinity or NaN can't be turned into 8-bit channels.
    private static let limit = 8.0

    @inline(__always)
    var isUsable: Bool { abs(l) <= Self.limit && abs(a) <= Self.limit && abs(b) <= Self.limit }

    var limited: OKLab {
        func bound(_ value: Double) -> Double { value.isNaN ? 0 : min(Self.limit, max(-Self.limit, value)) }
        return OKLab(l: bound(l), a: bound(a), b: bound(b))
    }
}

/// OKLCH: polar OKLab. Hue in degrees [0, 360).
public struct OKLCH: Hashable, Sendable, Codable {
    /// Below this chroma the hue angle carries no meaningful information and is
    /// reported as 0 ("powerless" in CSS Color 4 terms).
    public static let achromaticThreshold = 0.000_4
    /// Below this chroma a color reads as a neutral to most observers. The
    /// generator treats hue as unreliable below it rather than letting a gray's
    /// numerically noisy hue drive harmony decisions.
    public static let nearNeutralThreshold = 0.03

    public var l: Double
    public var c: Double
    public var h: Double

    public init(l: Double, c: Double, h: Double) {
        self.l = l; self.c = max(0, c); self.h = ColorMath.normalizeHue(h)
    }

    public var isAchromatic: Bool { c < Self.achromaticThreshold }
    public var isNearNeutral: Bool { c < Self.nearNeutralThreshold }

    public var lab: OKLab {
        let rad = h * .pi / 180
        return OKLab(l: l, a: c * cos(rad), b: c * sin(rad))
    }
}

/// HSL with hue in degrees, saturation and lightness in 0…1.
public struct HSL: Hashable, Sendable, Codable {
    public var h: Double
    public var s: Double
    public var l: Double
    public init(h: Double, s: Double, l: Double) { self.h = h; self.s = s; self.l = l }
}

/// HSV/HSB with hue in degrees, saturation and value in 0…1.
public struct HSV: Hashable, Sendable, Codable {
    public var h: Double
    public var s: Double
    public var v: Double
    public init(h: Double, s: Double, v: Double) { self.h = h; self.s = s; self.v = v }
}

/// CIE Lab relative to D50 (used by the ASE file format).
public struct CIELab: Hashable, Sendable, Codable {
    public var l: Double
    public var a: Double
    public var b: Double
    public init(l: Double, a: Double, b: Double) { self.l = l; self.a = a; self.b = b }
}
