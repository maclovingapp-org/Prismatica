import Foundation

/// Gamut mapping by OKLCH chroma reduction.
///
/// `map` implements the CSS Color 4 "binary search gamut mapping with local
/// MINDE" algorithm (https://www.w3.org/TR/css-color-4/#binsearch): lightness
/// and hue are held constant while chroma is reduced until the clipped result
/// is within one just-noticeable difference (ΔEOK 0.02) of the unclipped
/// color. This avoids the hue shifts and lightness jumps produced by naive RGB
/// channel clamping (see also Björn Ottosson, "sRGB gamut clipping",
/// https://bottosson.github.io/posts/gamutclipping/).
///
/// `strictlyReduceChroma` is a stricter variant used by the generator: it never
/// clips at all and returns the most chromatic in-gamut color at the same L
/// and h.
public enum GamutMapper {
    public static let justNoticeableDifference = 0.02
    static let searchEpsilon = 0.000_1

    public static func map(_ color: ColorValue, to space: RGBSpace) -> ColorValue {
        let origin = color.oklch
        if origin.l >= 1 { return ColorValue(rgb: RGB(r: 1, g: 1, b: 1), space: space, alpha: color.alpha).relabeled(color.authoredSpace) }
        if origin.l <= 0 { return ColorValue(rgb: RGB(r: 0, g: 0, b: 0), space: space, alpha: color.alpha).relabeled(color.authoredSpace) }
        if color.isInGamut(space) { return color }

        func clip(_ c: OKLCH) -> ColorValue {
            let v = ColorValue(oklch: c, alpha: color.alpha)
            return ColorValue(rgb: v.rgb(in: space).clamped, space: space, alpha: color.alpha)
        }

        var current = origin
        var clipped = clip(current)
        if clipped.lab.distance(to: current.lab) < justNoticeableDifference {
            return clipped.relabeled(color.authoredSpace)
        }

        var low = 0.0
        var high = origin.c
        var lowInGamut = true
        while high - low > searchEpsilon {
            let chroma = (low + high) / 2
            current.c = chroma
            let candidate = ColorValue(oklch: current, alpha: color.alpha)
            if lowInGamut && candidate.isInGamut(space) {
                low = chroma
                continue
            }
            clipped = clip(current)
            let e = clipped.lab.distance(to: current.lab)
            if e < justNoticeableDifference {
                if justNoticeableDifference - e < searchEpsilon { break }
                lowInGamut = false
                low = chroma
            } else {
                high = chroma
            }
        }
        return clipped.relabeled(color.authoredSpace)
    }

    /// Returns the color with chroma reduced until it lies inside `space`,
    /// preserving OKLCH lightness and hue exactly. Never clips channels.
    public static func strictlyReduceChroma(_ color: ColorValue, to space: RGBSpace) -> ColorValue {
        if color.isInGamut(space) { return color }
        let lch = color.oklch
        let l = ColorMath.clamp01(lch.l)
        let maxC = GamutBoundary.exactMaxChroma(l: l, h: lch.h, space: space)
        return ColorValue(oklch: OKLCH(l: l, c: min(lch.c, maxC), h: lch.h), alpha: color.alpha, authoredSpace: color.authoredSpace)
    }
}

extension ColorValue {
    fileprivate func relabeled(_ space: RGBSpace) -> ColorValue {
        var copy = self
        copy.authoredSpace = space
        return copy
    }
}

/// The maximum in-gamut OKLCH chroma for a given lightness and hue.
///
/// Generation samples chroma as a *fraction* of this limit so that "70 %
/// chroma" means the same visual intensity for a yellow and a blue even though
/// their absolute limits differ by a factor of three. Looking the limit up in a
/// precomputed table (bilinear, conservative) keeps candidate construction
/// cheap; `exactMaxChroma` is the ground truth used to build and verify it.
public enum GamutBoundary {
    static let lightnessSteps = 100
    static let hueStep = 2.0
    static let hueSteps = 180

    private static let srgbTable: [Double] = buildTable(.sRGB)
    private static let p3Table: [Double] = buildTable(.displayP3)

    private static let srgbCusps: [Double] = buildCusps(srgbTable)
    private static let p3Cusps: [Double] = buildCusps(p3Table)

    /// Lightness at which the hue reaches its maximum in-gamut chroma.
    public static func cuspLightness(h: Double, space: RGBSpace) -> Double {
        let cusps = space == .sRGB ? srgbCusps : p3Cusps
        let i = Int(ColorMath.normalizeHue(h) / hueStep) % hueSteps
        let j = (i + 1) % hueSteps
        let t = (ColorMath.normalizeHue(h) - Double(i) * hueStep) / hueStep
        return ColorMath.lerp(cusps[i], cusps[j], t)
    }

    private static func buildCusps(_ table: [Double]) -> [Double] {
        (0..<hueSteps).map { hi in
            var best = 0, bestC = -1.0
            for li in 0...lightnessSteps where table[li * hueSteps + hi] > bestC {
                bestC = table[li * hueSteps + hi]
                best = li
            }
            return Double(best) / Double(lightnessSteps)
        }
    }

    /// Forces table construction; call from a background task at launch.
    public static func warmUp() {
        _ = srgbTable.count + p3Table.count
    }

    public static func exactMaxChroma(l: Double, h: Double, space: RGBSpace) -> Double {
        if l <= 0 || l >= 1 { return 0 }
        var low = 0.0, high = 0.5
        for _ in 0..<26 {
            let mid = (low + high) / 2
            if ColorValue(oklch: OKLCH(l: l, c: mid, h: h)).isInGamut(space, epsilon: 0) {
                low = mid
            } else {
                high = mid
            }
        }
        return low
    }

    /// Conservative table lookup (minimum of the four neighbouring samples).
    /// Near hue cusps the true limit can dip fractionally below the corners,
    /// so callers that need a hard guarantee pass the resulting color through
    /// `GamutMapper.strictlyReduceChroma`, which is a no-op when in gamut.
    public static func maxChroma(l: Double, h: Double, space: RGBSpace) -> Double {
        let table = space == .sRGB ? srgbTable : p3Table
        let lPos = ColorMath.clamp01(l) * Double(lightnessSteps)
        let l0 = min(Int(lPos), lightnessSteps - 1)
        let hNorm = ColorMath.normalizeHue(h)
        let h0 = Int(hNorm / hueStep) % hueSteps
        let h1 = (h0 + 1) % hueSteps
        let row = hueSteps
        let v = min(
            table[l0 * row + h0], table[l0 * row + h1],
            table[(l0 + 1) * row + h0], table[(l0 + 1) * row + h1]
        )
        return v
    }

    private static func buildTable(_ space: RGBSpace) -> [Double] {
        var table = [Double](repeating: 0, count: (lightnessSteps + 1) * hueSteps)
        for li in 0...lightnessSteps {
            let l = Double(li) / Double(lightnessSteps)
            for hi in 0..<hueSteps {
                table[li * hueSteps + hi] = exactMaxChroma(l: l, h: Double(hi) * hueStep, space: space)
            }
        }
        return table
    }
}
