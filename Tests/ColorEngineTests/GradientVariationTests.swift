import Foundation
import Testing
import ColorEngine

@Suite("Gradients")
struct GradientTests {
    @Test("Endpoints are reproduced", arguments: InterpolationSpace.allCases)
    func endpoints(space: InterpolationSpace) {
        var rng = SeededGenerator(seed: 800)
        for _ in 0..<500 {
            let a = rng.srgbColor(), b = rng.srgbColor()
            for hue in HueInterpolation.allCases {
                let start = GradientInterpolator.interpolate(a, b, t: 0, space: space, hue: hue)
                let end = GradientInterpolator.interpolate(a, b, t: 1, space: space, hue: hue)
                #expect(start.distance(to: a) < 1e-6)
                #expect(end.distance(to: b) < 1e-6)
                #expect(start.hex == a.hex && end.hex == b.hex)
                let mid = GradientInterpolator.interpolate(a, b, t: 0.5, space: space, hue: hue)
                #expect(mid.isInGamut(.sRGB) && mid.isFinite)
            }
            // t is clamped.
            #expect(GradientInterpolator.interpolate(a, b, t: -1, space: space).distance(to: a) < 1e-6)
            #expect(GradientInterpolator.interpolate(a, b, t: 2, space: space).distance(to: b) < 1e-6)
        }
    }

    @Test("Hue interpolation methods take the documented path")
    func huePaths() {
        let a = oklch(0.7, 0.1, 30), b = oklch(0.7, 0.1, 90)
        func midHue(_ x: ColorValue, _ y: ColorValue, _ method: HueInterpolation) -> Double {
            GradientInterpolator.interpolate(x, y, t: 0.5, hue: method).oklch.h
        }
        #expect(ColorMath.hueDistance(midHue(a, b, .shorter), 60) < 0.5)
        #expect(ColorMath.hueDistance(midHue(a, b, .longer), 240) < 0.5)
        #expect(ColorMath.hueDistance(midHue(a, b, .increasing), 60) < 0.5)
        #expect(ColorMath.hueDistance(midHue(a, b, .decreasing), 240) < 0.5)
        // Reversed endpoints: increasing wraps the long way, decreasing the short way.
        #expect(ColorMath.hueDistance(midHue(b, a, .increasing), 240) < 0.5)
        #expect(ColorMath.hueDistance(midHue(b, a, .decreasing), 60) < 0.5)
        // Across 0°: shorter goes through 0, not through 180.
        let c = oklch(0.7, 0.1, 340), d = oklch(0.7, 0.1, 20)
        #expect(ColorMath.hueDistance(midHue(c, d, .shorter), 0) < 0.5)
        #expect(ColorMath.hueDistance(midHue(c, d, .longer), 180) < 0.5)
    }

    @Test("OKLCH keeps chroma through the middle; OKLab passes through gray for complements")
    func spaces() {
        let a = oklch(0.65, 0.12, 40), b = oklch(0.65, 0.12, 220)
        let lchMid = GradientInterpolator.interpolate(a, b, t: 0.5, space: .oklch)
        let labMid = GradientInterpolator.interpolate(a, b, t: 0.5, space: .oklab)
        #expect(abs(lchMid.oklch.c - 0.12) < 0.005)
        #expect(labMid.oklch.c < 0.01)
        #expect(abs(labMid.oklch.l - 0.65) < 1e-6)
    }

    @Test("Achromatic endpoints borrow the other endpoint's hue")
    func powerlessHue() {
        let blue = hex("#1E63C4")
        for t in stride(from: 0.1, through: 0.9, by: 0.1) {
            let fromWhite = GradientInterpolator.interpolate(.white, blue, t: t)
            #expect(ColorMath.hueDistance(fromWhite.oklch.h, blue.oklch.h) < 2, "t=\(t): \(fromWhite)")
            let fromBlack = GradientInterpolator.interpolate(blue, .black, t: t)
            #expect(ColorMath.hueDistance(fromBlack.oklch.h, blue.oklch.h) < 2)
        }
        // White → blue midpoint is a light blue, not a pink or a gray.
        let mid = GradientInterpolator.interpolate(.white, blue, t: 0.5)
        #expect(HueFamily.classify(mid) == .blue)
        #expect(mid.oklch.c > 0.05)
        // Gray → gray stays gray.
        #expect(GradientInterpolator.interpolate(.white, .black, t: 0.5).oklch.c < 1e-6)
    }

    @Test("Tinted near-neutral endpoints are reproduced exactly while the interior borrows the hue")
    func tintedNeutralEndpoints() {
        // Regression: borrowing the blue hue used to move a warm gray's own
        // endpoint by up to 2·C (ΔEOK ≈ 0.03 here), so the gradient did not
        // start at the user's color.
        let warmGray = hex("#9A9186"), blue = hex("#1E63C4")
        #expect(warmGray.oklch.isNearNeutral && warmGray.oklch.c > 0.01)
        for hue in HueInterpolation.allCases {
            #expect(GradientInterpolator.interpolate(warmGray, blue, t: 0, hue: hue).distance(to: warmGray) < 1e-9)
            #expect(GradientInterpolator.interpolate(blue, warmGray, t: 1, hue: hue).distance(to: warmGray) < 1e-9)
            #expect(GradientInterpolator.interpolate(warmGray, blue, t: 1, hue: hue).distance(to: blue) < 1e-9)
        }
        // No detour through other hues: every interior stop stays near blue.
        for t in stride(from: 0.25, through: 0.95, by: 0.1) {
            let c = GradientInterpolator.interpolate(warmGray, blue, t: t)
            #expect(ColorMath.hueDistance(c.oklch.h, blue.oklch.h) < 15, "t=\(t): \(c)")
        }
    }

    @Test("Stops span multi-color paths and hit every waypoint")
    func stops() {
        let path = palette(["#FF0000", "#00AA00", "#0000FF"])
        let stops = GradientInterpolator.stops(through: path, count: 5)
        #expect(stops.count == 5)
        #expect(stops[0].hex == "#FF0000" && stops[2].hex == "#00AA00" && stops[4].hex == "#0000FF")
        #expect(GradientInterpolator.stops(through: path, count: 1) == path)
        #expect(GradientInterpolator.stops(through: [hex("#FF0000")], count: 5) == [hex("#FF0000")])
        let p3 = GradientInterpolator.stops(through: [ColorValue(rgb: RGB(r: 1, g: 0, b: 0), space: .displayP3), .white],
                                            count: 7, gamut: .displayP3)
        #expect(p3.allSatisfy { $0.isInGamut(.displayP3) })
        #expect(!p3[0].isInGamut(.sRGB))
    }

    @Test("Alpha interpolates linearly")
    func alpha() {
        let a = hex("#FF0000").with(alpha: 0.2), b = hex("#0000FF")
        #expect(abs(GradientInterpolator.interpolate(a, b, t: 0.5).alpha - 0.6) < 1e-12)
    }
}

@Suite("Variations")
struct VariationTests {
    static let sources = palette(["#1E88E5", "#E53935", "#FDD835", "#43A047", "#808080", "#FFFFFF", "#000000"])
        + [ColorValue(rgb: RGB(r: 0, g: 1, b: 0), space: .displayP3), hex("#8E24AA").with(alpha: 0.5)]

    @Test("Every kind returns the requested count, in gamut, preserving alpha", arguments: VariationKind.allCases)
    func counts(kind: VariationKind) {
        for source in Self.sources {
            for steps in [1, 3, 5, 9, 12] {
                for gamut in RGBSpace.allCases {
                    let out = ColorVariations.make(source, kind: kind, steps: steps, gamut: gamut)
                    #expect(out.count == max(3, steps))
                    for c in out {
                        #expect(c.isInGamut(gamut), "\(kind) of \(source)")
                        #expect(c.isFinite)
                        #expect(c.alpha == source.alpha)
                    }
                }
            }
        }
    }

    @Test("Each family moves in its documented direction")
    func directions() {
        let blue = hex("#1E88E5")
        let lch = blue.oklch
        let shades = ColorVariations.make(blue, kind: .shades).map(\.oklch.l)
        #expect(shades == shades.sorted(by: >) && abs(shades[0] - lch.l) < 1e-9)
        let tints = ColorVariations.make(blue, kind: .tints).map(\.oklch.l)
        #expect(tints == tints.sorted() && abs(tints[0] - lch.l) < 1e-9)
        let tones = ColorVariations.make(blue, kind: .tones).map(\.oklch)
        #expect(tones.map(\.c) == tones.map(\.c).sorted(by: >))
        #expect(tones.allSatisfy { abs($0.l - lch.l) < 1e-9 })
        #expect(tones.last.map { $0.c < 1e-9 } == true)
        let saturation = ColorVariations.make(blue, kind: .saturation).map(\.oklch)
        #expect(saturation.first.map { $0.c < 1e-9 } == true)
        #expect(saturation.last.map { abs($0.c - GamutBoundary.exactMaxChroma(l: lch.l, h: lch.h, space: .sRGB)) < 1e-6 } == true)
        let hue = ColorVariations.make(blue, kind: .hue).map(\.oklch.h)
        #expect(ColorMath.hueDistance(hue[0], lch.h - 60) < 1e-6)
        #expect(ColorMath.hueDistance(hue[4], lch.h) < 1e-6)
        #expect(ColorMath.hueDistance(hue[8], lch.h + 60) < 1e-6)
        let luminance = ColorVariations.make(blue, kind: .luminance).map(\.oklch.l)
        #expect(abs(luminance[0] - 0.12) < 1e-9 && abs(luminance[8] - 0.96) < 1e-9)
        #expect(luminance == luminance.sorted())
        // Temperature: cool end toward 235°, warm end toward 55°, source in the middle.
        let orange = hex("#E07A2F")
        let temp = ColorVariations.make(orange, kind: .temperature).map(\.oklch)
        #expect(Temperature.warmth(hue: temp[0].h) < Temperature.warmth(hue: orange.oklch.h))
        #expect(ColorMath.hueDistance(temp[4].h, orange.oklch.h) < 1e-6)
        #expect(ColorMath.hueDistance(temp[8].h, 55) <= ColorMath.hueDistance(orange.oklch.h, 55))
        // Grays gain a hint of chroma at the temperature extremes.
        let grayTemp = ColorVariations.make(hex("#808080"), kind: .temperature)
        #expect(grayTemp[0].oklch.c > 0.02 && grayTemp[8].oklch.c > 0.02)
    }

    @Test("Harmony suggestions and similar colors")
    func suggestions() {
        let blue = hex("#1E88E5")
        let suggestions = ColorVariations.harmonySuggestions(for: blue)
        #expect(suggestions.map(\.name) == ["Complementary", "Analogous", "Split complementary", "Triadic", "Tetradic"])
        #expect(suggestions.map(\.colors.count) == [2, 3, 3, 3, 4])
        let complement = suggestions[0].colors[1]
        #expect(ColorMath.hueDistance(complement.oklch.h, blue.oklch.h + 180) < 1e-6)
        #expect(suggestions.flatMap(\.colors).allSatisfy { $0.isInGamut(.sRGB) })

        let similar = ColorVariations.similar(to: blue)
        #expect(similar.count == 8)
        let distances = similar.map { $0.distance(to: blue) }
        #expect(distances == distances.sorted())
        #expect(distances.allSatisfy { $0 > 0.01 && $0 < 0.1 })
        #expect(ColorVariations.similar(to: blue, count: 3).count == 3)
    }
}
