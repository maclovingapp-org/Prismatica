import Foundation

/// Low-level color math shared by every conversion in the engine.
///
/// All matrices come from CSS Color Module Level 4 (§ 18, "Sample code for
/// color conversions", https://www.w3.org/TR/css-color-4/#color-conversion-code)
/// and use the D65 white point unless explicitly noted. Keeping them in one
/// place makes the provenance auditable and lets the tests pin them.
public enum ColorMath {
    public typealias Vector3 = (Double, Double, Double)

    /// A row-major 3×3 matrix.
    public struct Matrix3: Sendable, Equatable {
        public let m: [Double] // 9 elements, row-major

        public init(_ rows: [[Double]]) {
            precondition(rows.count == 3 && rows.allSatisfy { $0.count == 3 })
            m = rows.flatMap { $0 }
        }

        @inline(__always)
        public func apply(_ v: Vector3) -> Vector3 {
            (
                m[0] * v.0 + m[1] * v.1 + m[2] * v.2,
                m[3] * v.0 + m[4] * v.1 + m[5] * v.2,
                m[6] * v.0 + m[7] * v.1 + m[8] * v.2
            )
        }

        public static func * (lhs: Matrix3, rhs: Matrix3) -> Matrix3 {
            var rows: [[Double]] = []
            for r in 0..<3 {
                var row: [Double] = []
                for c in 0..<3 {
                    row.append(lhs.m[r * 3] * rhs.m[c] + lhs.m[r * 3 + 1] * rhs.m[3 + c] + lhs.m[r * 3 + 2] * rhs.m[6 + c])
                }
                rows.append(row)
            }
            return Matrix3(rows)
        }

        public static let identity = Matrix3([[1, 0, 0], [0, 1, 0], [0, 0, 1]])

        /// Linear interpolation between two matrices, used for partial-severity
        /// color-vision simulation.
        public static func lerp(_ a: Matrix3, _ b: Matrix3, _ t: Double) -> Matrix3 {
            var rows: [[Double]] = []
            for r in 0..<3 {
                rows.append((0..<3).map { c in a.m[r * 3 + c] + (b.m[r * 3 + c] - a.m[r * 3 + c]) * t })
            }
            return Matrix3(rows)
        }
    }

    // MARK: - RGB spaces ↔ XYZ (D65)

    public static let linearSRGBToXYZ = Matrix3([
        [0.41239079926595934, 0.357584339383878, 0.1804807884018343],
        [0.21263900587151027, 0.715168678767756, 0.07219231536073371],
        [0.01933081871559182, 0.11919477979462598, 0.9505321522496607],
    ])

    public static let xyzToLinearSRGB = Matrix3([
        [3.2409699419045226, -1.537383177570094, -0.4986107602930034],
        [-0.9692436362808796, 1.8759675015077202, 0.04155505740717559],
        [0.05563007969699366, -0.20397695888897652, 1.0569715142428786],
    ])

    public static let linearP3ToXYZ = Matrix3([
        [0.4865709486482162, 0.26566769316909306, 0.1982172852343625],
        [0.2289745640697488, 0.6917385218365064, 0.079286914093745],
        [0.0000000000000000, 0.04511338185890264, 1.043944368900976],
    ])

    public static let xyzToLinearP3 = Matrix3([
        [2.493496911941425, -0.9313836179191239, -0.40271078445071684],
        [-0.8294889695615747, 1.7626640603183463, 0.023624685841943577],
        [0.03584583024378447, -0.07617238926804182, 0.9568845240076872],
    ])

    // MARK: - OKLab (Björn Ottosson, as standardized in CSS Color 4)

    public static let xyzToLMS = Matrix3([
        [0.8190224379967030, 0.3619062600528904, -0.1288737815209879],
        [0.0329836539323885, 0.9292868615863434, 0.0361446663506424],
        [0.0481771893596242, 0.2642395317527308, 0.6335478284694309],
    ])

    public static let lmsToXYZ = Matrix3([
        [1.2268798758459243, -0.5578149944602171, 0.2813910456659647],
        [-0.0405757452148008, 1.1122868032803170, -0.0717110580655164],
        [-0.0763729366746601, -0.4214933324022432, 1.5869240198367816],
    ])

    public static let lmsPrimeToOKLab = Matrix3([
        [0.2104542683093140, 0.7936177747023054, -0.0040720430116193],
        [1.9779985324311684, -2.4285922420485799, 0.4505937096174110],
        [0.0259040424655478, 0.7827717124575296, -0.8086757549230774],
    ])

    public static let okLabToLMSPrime = Matrix3([
        [1.0000000000000000, 0.3963377773761749, 0.2158037573099136],
        [1.0000000000000000, -0.1055613458156586, -0.0638541728258133],
        [1.0000000000000000, -0.0894841775298119, -1.2914855480194092],
    ])

    // Pre-multiplied shortcuts (linear RGB → LMS) avoid a matrix multiply per conversion.
    public static let linearSRGBToLMS = xyzToLMS * linearSRGBToXYZ
    public static let lmsToLinearSRGB = xyzToLinearSRGB * lmsToXYZ
    public static let linearP3ToLMS = xyzToLMS * linearP3ToXYZ
    public static let lmsToLinearP3 = xyzToLinearP3 * lmsToXYZ

    // MARK: - Chromatic adaptation (Bradford), used for CIE Lab D50 in ASE files

    public static let d65ToD50 = Matrix3([
        [1.0479297925449969, 0.022946870601609652, -0.05019226628920524],
        [0.02962780877005599, 0.9904344267538799, -0.017073799063418826],
        [-0.009243040646204504, 0.015055191490298152, 0.7518742814281371],
    ])

    public static let d50ToD65 = Matrix3([
        [0.955473421488075, -0.02309845494876471, 0.06325924320057072],
        [-0.0283697093338637, 1.0099953980813041, 0.021041441191917323],
        [0.012314014864481998, -0.020507649298898964, 1.330365926242124],
    ])

    public static let d50White: Vector3 = (0.3457 / 0.3585, 1.0, (1.0 - 0.3457 - 0.3585) / 0.3585)

    // MARK: - Transfer functions

    /// The sRGB electro-optical transfer function (also used by Display P3).
    /// Sign-preserving so that extended-range values round-trip.
    @inline(__always)
    public static func decodeSRGB(_ v: Double) -> Double {
        let a = abs(v)
        let r = a <= 0.04045 ? a / 12.92 : pow((a + 0.055) / 1.055, 2.4)
        return v < 0 ? -r : r
    }

    @inline(__always)
    public static func encodeSRGB(_ v: Double) -> Double {
        let a = abs(v)
        let r = a <= 0.0031308 ? a * 12.92 : 1.055 * pow(a, 1.0 / 2.4) - 0.055
        return v < 0 ? -r : r
    }

    // MARK: - Helpers

    @inline(__always)
    public static func clamp01(_ v: Double) -> Double { min(max(v, 0), 1) }

    @inline(__always)
    public static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { min(max(v, lo), hi) }

    @inline(__always)
    public static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

    /// Normalizes an angle in degrees into [0, 360).
    @inline(__always)
    public static func normalizeHue(_ h: Double) -> Double {
        guard h.isFinite else { return 0 }
        let r = h.truncatingRemainder(dividingBy: 360)
        return r < 0 ? r + 360 : r
    }

    /// Smallest absolute angular distance in degrees, in [0, 180].
    @inline(__always)
    public static func hueDistance(_ a: Double, _ b: Double) -> Double {
        let d = abs(normalizeHue(a) - normalizeHue(b))
        return d > 180 ? 360 - d : d
    }

    /// Signed shortest-arc difference b − a in (−180, 180].
    @inline(__always)
    public static func signedHueDelta(from a: Double, to b: Double) -> Double {
        var d = normalizeHue(b) - normalizeHue(a)
        if d > 180 { d -= 360 }
        if d <= -180 { d += 360 }
        return d
    }

    /// Hermite smoothstep, 0 below `edge0`, 1 above `edge1`.
    @inline(__always)
    public static func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        guard edge1 != edge0 else { return x < edge0 ? 0 : 1 }
        let t = clamp01((x - edge0) / (edge1 - edge0))
        return t * t * (3 - 2 * t)
    }

    /// Circular mean of hue angles weighted by `weights`; returns nil when the
    /// resultant vector is too short to define a direction.
    public static func circularMean(_ hues: [Double], weights: [Double]? = nil) -> Double? {
        var x = 0.0, y = 0.0, total = 0.0
        for (i, h) in hues.enumerated() {
            let w = weights?[i] ?? 1
            x += cos(h * .pi / 180) * w
            y += sin(h * .pi / 180) * w
            total += w
        }
        guard total > 0, hypot(x, y) / total > 1e-6 else { return nil }
        return normalizeHue(atan2(y, x) * 180 / .pi)
    }
}
