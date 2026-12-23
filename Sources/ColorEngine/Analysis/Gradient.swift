import Foundation

/// Hue interpolation methods from CSS Color 4 § 12.4.
public enum HueInterpolation: String, CaseIterable, Codable, Sendable, Identifiable {
    case shorter, longer, increasing, decreasing

    public var id: String { rawValue }
    public var displayName: String { rawValue.capitalized }
}

public enum InterpolationSpace: String, CaseIterable, Codable, Sendable, Identifiable {
    case oklch, oklab

    public var id: String { rawValue }
    public var displayName: String { self == .oklch ? "OKLCH" : "OKLab" }
}

public enum GradientInterpolator {
    /// Interpolates between two colors at `t` in 0…1.
    ///
    /// In OKLCH, a "powerless" hue (achromatic endpoint) borrows the other
    /// endpoint's hue so a gradient from white to blue stays blue instead of
    /// sweeping through red (CSS Color 4 § 12.4, missing components).
    public static func interpolate(_ a: ColorValue, _ b: ColorValue, t: Double,
                                   space: InterpolationSpace = .oklch,
                                   hue: HueInterpolation = .shorter,
                                   gamut: RGBSpace = .sRGB) -> ColorValue {
        let t = ColorMath.clamp01(t)
        let alpha = ColorMath.lerp(a.alpha, b.alpha, t)
        switch space {
        case .oklab:
            let lab = OKLab(l: ColorMath.lerp(a.lab.l, b.lab.l, t),
                            a: ColorMath.lerp(a.lab.a, b.lab.a, t),
                            b: ColorMath.lerp(a.lab.b, b.lab.b, t))
            return GamutMapper.map(ColorValue(lab: lab, alpha: alpha), to: gamut)
        case .oklch:
            var ca = a.oklch, cb = b.oklch
            // A borrowed hue changes a near-neutral endpoint by up to 2·C, so
            // the difference is added back with a weight that fades toward
            // the other end: endpoints stay exact, the interior keeps the
            // borrowed hue.
            var startOffset = (a: 0.0, b: 0.0), endOffset = (a: 0.0, b: 0.0)
            if ca.isNearNeutral && !cb.isNearNeutral {
                ca.h = cb.h
                startOffset = (a.lab.a - ca.lab.a, a.lab.b - ca.lab.b)
            }
            if cb.isNearNeutral && !ca.isNearNeutral {
                cb.h = ca.h
                endOffset = (b.lab.a - cb.lab.a, b.lab.b - cb.lab.b)
            }
            let h1 = ca.h
            var h2 = cb.h
            switch hue {
            case .shorter:
                if h2 - h1 > 180 { h2 -= 360 } else if h2 - h1 < -180 { h2 += 360 }
            case .longer:
                if 0 < h2 - h1 && h2 - h1 < 180 { h2 -= 360 } else if -180 < h2 - h1 && h2 - h1 <= 0 { h2 += 360 }
            case .increasing:
                if h2 < h1 { h2 += 360 }
            case .decreasing:
                if h1 < h2 { h2 -= 360 }
            }
            let lch = OKLCH(l: ColorMath.lerp(ca.l, cb.l, t), c: ColorMath.lerp(ca.c, cb.c, t), h: ColorMath.lerp(h1, h2, t))
            var lab = lch.lab
            lab.a += (1 - t) * startOffset.a + t * endOffset.a
            lab.b += (1 - t) * startOffset.b + t * endOffset.b
            return GamutMapper.map(ColorValue(lab: lab, alpha: alpha), to: gamut)
        }
    }

    /// Evenly spaced stops across a multi-color path.
    public static func stops(through colors: [ColorValue], count: Int,
                             space: InterpolationSpace = .oklch, hue: HueInterpolation = .shorter,
                             gamut: RGBSpace = .sRGB) -> [ColorValue] {
        guard colors.count > 1, count > 1 else { return colors }
        return (0..<count).map { i in
            let position = Double(i) / Double(count - 1) * Double(colors.count - 1)
            let segment = min(Int(position), colors.count - 2)
            return interpolate(colors[segment], colors[segment + 1], t: position - Double(segment),
                               space: space, hue: hue, gamut: gamut)
        }
    }
}

/// Families of single-color variations shown in the inspector.
public enum VariationKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case shades, tints, tones, saturation, hue, temperature, luminance

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .shades: "Shades"
        case .tints: "Tints"
        case .tones: "Tones"
        case .saturation: "Saturation"
        case .hue: "Hue"
        case .temperature: "Temperature"
        case .luminance: "Luminance"
        }
    }

    public var summary: String {
        switch self {
        case .shades: "Mixed toward black in OKLab"
        case .tints: "Mixed toward white in OKLab"
        case .tones: "Mixed toward the gray of equal lightness"
        case .saturation: "Chroma from gray to the gamut limit"
        case .hue: "Hue rotated ±60° at constant L and C"
        case .temperature: "Hue pulled toward cool blue or warm orange"
        case .luminance: "Lightness steps at constant hue and chroma"
        }
    }
}

public enum ColorVariations {
    /// `steps` variations, ordered from one extreme to the other. The source
    /// color's own position is included where the family passes through it.
    public static func make(_ color: ColorValue, kind: VariationKind, steps: Int = 9, gamut: RGBSpace = .sRGB) -> [ColorValue] {
        let lch = color.oklch
        let n = max(3, steps)
        func fit(_ c: ColorValue) -> ColorValue {
            var out = GamutMapper.strictlyReduceChroma(c, to: gamut)
            out.alpha = color.alpha
            return out
        }
        func ramp(_ i: Int) -> Double { Double(i) / Double(n - 1) }
        switch kind {
        case .shades:
            return (0..<n).map { i in
                let t = ramp(i) * 0.85
                return fit(ColorValue(lab: OKLab(l: color.lab.l * (1 - t), a: color.lab.a * (1 - t), b: color.lab.b * (1 - t))))
            }
        case .tints:
            return (0..<n).map { i in
                let t = ramp(i) * 0.9
                return fit(ColorValue(lab: OKLab(l: ColorMath.lerp(color.lab.l, 1, t), a: color.lab.a * (1 - t), b: color.lab.b * (1 - t))))
            }
        case .tones:
            return (0..<n).map { i in fit(ColorValue(oklch: OKLCH(l: lch.l, c: lch.c * (1 - ramp(i)), h: lch.h))) }
        case .saturation:
            let maxC = GamutBoundary.exactMaxChroma(l: lch.l, h: lch.h, space: gamut)
            return (0..<n).map { i in fit(ColorValue(oklch: OKLCH(l: lch.l, c: maxC * ramp(i), h: lch.h))) }
        case .hue:
            return (0..<n).map { i in fit(ColorValue(oklch: OKLCH(l: lch.l, c: lch.c, h: lch.h - 60 + 120 * ramp(i)))) }
        case .temperature:
            // Cool end pulls toward 235°, warm end toward 55°, at most 45°.
            return (0..<n).map { i in
                let t = ramp(i) * 2 - 1
                let target = t < 0 ? 235.0 : 55.0
                let delta = ColorMath.signedHueDelta(from: lch.h, to: target)
                let move = max(-45, min(45, delta)) * abs(t)
                return fit(ColorValue(oklch: OKLCH(l: lch.l, c: max(lch.c, lch.isNearNeutral ? 0.03 * abs(t) : lch.c), h: lch.h + move)))
            }
        case .luminance:
            return (0..<n).map { i in fit(ColorValue(oklch: OKLCH(l: 0.12 + 0.84 * ramp(i), c: lch.c, h: lch.h))) }
        }
    }

    /// Harmony suggestions built around a single color.
    public static func harmonySuggestions(for color: ColorValue, gamut: RGBSpace = .sRGB) -> [(name: String, colors: [ColorValue])] {
        let lch = color.oklch
        let c = max(lch.c, 0.06)
        func at(_ offset: Double, l: Double? = nil) -> ColorValue {
            GamutMapper.strictlyReduceChroma(ColorValue(oklch: OKLCH(l: l ?? lch.l, c: c, h: lch.h + offset)), to: gamut)
        }
        return [
            ("Complementary", [color, at(180)]),
            ("Analogous", [at(-30), color, at(30)]),
            ("Split complementary", [color, at(150), at(210)]),
            ("Triadic", [color, at(120), at(240)]),
            ("Tetradic", [color, at(60), at(180), at(240)]),
        ]
    }

    /// Perceptually close alternatives (small L/C/h moves), nearest first.
    public static func similar(to color: ColorValue, count: Int = 8, gamut: RGBSpace = .sRGB) -> [ColorValue] {
        let lch = color.oklch
        let moves: [(Double, Double, Double)] = [
            (0.04, 0, 0), (-0.04, 0, 0), (0, 0.025, 0), (0, -0.025, 0),
            (0, 0, 10), (0, 0, -10), (0.03, 0.02, 6), (-0.03, -0.02, -6),
            (0.06, -0.02, 0), (-0.06, 0.02, 0), (0, 0, 20), (0, 0, -20),
        ]
        var out: [ColorValue] = []
        for (dl, dc, dh) in moves {
            let candidate = GamutMapper.strictlyReduceChroma(
                ColorValue(oklch: OKLCH(l: ColorMath.clamp01(lch.l + dl), c: max(0, lch.c + dc), h: lch.h + dh), alpha: color.alpha),
                to: gamut)
            if candidate.distance(to: color) > 0.01 && !out.contains(where: { $0.distance(to: candidate) < 0.01 }) {
                out.append(candidate)
            }
        }
        return Array(out.sorted { $0.distance(to: color) < $1.distance(to: color) }.prefix(count))
    }
}
