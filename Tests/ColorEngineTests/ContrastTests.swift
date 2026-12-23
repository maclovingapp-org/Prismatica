import Foundation
import Testing
import ColorEngine

@Suite("WCAG contrast")
struct ContrastRatioTests {
    @Test("White on black is 21:1, identical colors are 1:1")
    func extremes() {
        #expect(abs(Contrast.ratio(.white, .black) - 21) < 1e-9)
        #expect(abs(Contrast.ratio(.black, .white) - 21) < 1e-9)
        var rng = SeededGenerator(seed: 200)
        for _ in 0..<500 {
            let c = rng.srgbColor()
            #expect(abs(Contrast.ratio(c, c) - 1) < 1e-12)
        }
        #expect(abs(Contrast.relativeLuminance(.white) - 1) < 1e-12)
        #expect(abs(Contrast.relativeLuminance(.black)) < 1e-12)
        #expect(abs(Contrast.relativeLuminance(hex("#808080")) - 0.21586) < 1e-5)
    }

    struct Pair: Sendable, CustomTestStringConvertible {
        let foreground: String
        let background: String
        let expected: Double
        var testDescription: String { "\(foreground) on \(background)" }
    }

    /// Published WCAG pairs (WebAIM contrast checker values).
    static let published: [Pair] = [
        .init(foreground: "#767676", background: "#FFFFFF", expected: 4.54),
        .init(foreground: "#777777", background: "#FFFFFF", expected: 4.48),
        .init(foreground: "#595959", background: "#FFFFFF", expected: 7.00),
        .init(foreground: "#949494", background: "#FFFFFF", expected: 3.03),
        .init(foreground: "#0000FF", background: "#FFFFFF", expected: 8.59),
        .init(foreground: "#FF0000", background: "#FFFFFF", expected: 4.00),
        .init(foreground: "#FFFFFF", background: "#000000", expected: 21.00),
    ]

    @Test("Published WCAG pairs", arguments: published)
    func publishedPairs(_ pair: Pair) {
        let ratio = Contrast.ratio(hex(pair.foreground), hex(pair.background))
        #expect(abs(ratio - pair.expected) < 0.006, "got \(ratio)")
    }

    @Test("AA threshold boundary: #767676 passes, #777777 fails on white")
    func aaBoundary() {
        let pass = Contrast.report(hex("#767676"), on: .white)
        let fail = Contrast.report(hex("#777777"), on: .white)
        #expect(pass.passesAANormal && pass.passes(.aaNormal) && pass.badge == "AA")
        #expect(!fail.passesAANormal && fail.passesAALarge && fail.badge == "AA Large")
        #expect(Contrast.report(.black, on: .white).badge == "AAA")
        #expect(Contrast.report(hex("#EEEEEE"), on: .white).badge == "Fail")
    }

    @Test("Contrast is symmetric and bounded for opaque colors")
    func symmetric() {
        var rng = SeededGenerator(seed: 201)
        for _ in 0..<3000 {
            let a = rng.srgbColor(), b = rng.srgbColor()
            let ab = Contrast.ratio(a, b), ba = Contrast.ratio(b, a)
            #expect(abs(ab - ba) < 1e-12)
            #expect(ab >= 1 && ab <= 21 + 1e-9)
        }
    }

    @Test("Out-of-gamut colors are gamut-mapped before measuring")
    func outOfGamut() {
        let p3Green = ColorValue(rgb: RGB(r: 0, g: 1, b: 0), space: .displayP3)
        let ratio = Contrast.ratio(p3Green, .black)
        #expect(ratio.isFinite && ratio > 1 && ratio <= 21)
        #expect(abs(ratio - Contrast.ratio(p3Green.mapped(to: .sRGB), .black)) < 1e-12)
    }
}

@Suite("Alpha compositing")
struct ContrastAlphaTests {
    @Test("Compositing endpoints and the linear-light midpoint")
    func compositing() {
        let red = hex("#FF0000")
        #expect(Contrast.composite(red, over: .white) == red)
        let transparent = Contrast.composite(red.with(alpha: 0), over: hex("#336699"))
        #expect(transparent.distance(to: hex("#336699")) < 1e-9)
        #expect(transparent.alpha == 1)
        // 50 % black over white is 0.5 linear light → sRGB 0.7354 → #BCBCBC.
        let half = Contrast.composite(ColorValue.black.with(alpha: 0.5), over: .white)
        #expect(half.hex == "#BCBCBC")
        #expect(abs(Contrast.relativeLuminance(half) - 0.5) < 1e-9)
    }

    @Test("Ratio accounts for foreground and background alpha")
    func ratioWithAlpha() {
        #expect(abs(Contrast.ratio(ColorValue.black.with(alpha: 0), .white) - 1) < 1e-9)
        #expect(abs(Contrast.ratio(ColorValue.black.with(alpha: 0.5), .white) - 1.05 / 0.55) < 1e-9)
        // A translucent background is composited over white first.
        #expect(abs(Contrast.ratio(.black, ColorValue.white.with(alpha: 0)) - 21) < 1e-9)
        // Contrast grows monotonically with foreground opacity.
        var previous = 1.0
        for step in 1...20 {
            let r = Contrast.ratio(hex("#1E88E5").with(alpha: Double(step) / 20), .white)
            #expect(r >= previous - 1e-12)
            previous = r
        }
        #expect(abs(previous - Contrast.ratio(hex("#1E88E5"), .white)) < 1e-12)
    }
}

@Suite("Foreground selection and nearest compliant color")
struct ContrastAdjustmentTests {
    @Test("bestForeground reaches 4.5:1 wherever black or white can, preferring the soft tones")
    func bestForeground() {
        var backgrounds: [ColorValue] = (0...255).map { ColorValue(r8: $0, g8: $0, b8: $0) }
        var rng = SeededGenerator(seed: 210)
        for _ in 0..<3000 { backgrounds.append(rng.srgbColor()) }
        var softCount = 0
        for bg in backgrounds {
            let fg = Contrast.bestForeground(on: bg)
            #expect([Contrast.nearBlack, Contrast.nearWhite, .black, .white].contains(fg))
            let achievable = max(Contrast.ratio(.black, bg), Contrast.ratio(.white, bg))
            if achievable >= 4.5 {
                #expect(Contrast.ratio(fg, bg) >= 4.5, "\(fg.hex) on \(bg.hex): \(Contrast.ratio(fg, bg))")
            }
            if fg == Contrast.nearBlack || fg == Contrast.nearWhite { softCount += 1 }
            // Soft tones are used whenever one of them already passes.
            if max(Contrast.ratio(Contrast.nearBlack, bg), Contrast.ratio(Contrast.nearWhite, bg)) >= 4.5 {
                #expect(fg == Contrast.nearBlack || fg == Contrast.nearWhite)
            }
        }
        #expect(Double(softCount) / Double(backgrounds.count) > 0.8)
        #expect(Contrast.bestForeground(on: .white) == Contrast.nearBlack)
        #expect(Contrast.bestForeground(on: .black) == Contrast.nearWhite)
        #expect(Contrast.bestForeground(on: hex("#FFEB3B")) == Contrast.nearBlack)
        #expect(Contrast.bestForeground(on: hex("#0D47A1")) == Contrast.nearWhite)
    }

    @Test("bestForeground on mid gray #787878 picks black (4.76:1), not white (4.42:1)")
    func bestForegroundMidGrayRegression() {
        let bg = hex("#787878")
        let fg = Contrast.bestForeground(on: bg)
        #expect(Contrast.ratio(fg, bg) >= 4.5)
        #expect(fg == .black)
    }

    @Test("bestForeground composites translucent backgrounds over white")
    func bestForegroundTranslucent() {
        #expect(Contrast.bestForeground(on: ColorValue.black.with(alpha: 0.05)) == Contrast.nearBlack)
    }

    @Test("nearestCompliant reaches the target when feasible and preserves hue", arguments: [3.0, 4.5, 7.0])
    func nearestCompliant(target: Double) {
        var rng = SeededGenerator(seed: 220 + UInt64(target * 10))
        var adjusted = 0, infeasible = 0
        for _ in 0..<400 {
            let fg = rng.srgbColor(), bg = rng.srgbColor()
            let feasible = max(Contrast.ratio(.white, bg), Contrast.ratio(.black, bg)) >= target
            guard let result = Contrast.nearestCompliant(adjusting: fg, against: bg, targetRatio: target) else {
                infeasible += 1
                #expect(!feasible, "nil although black/white reach \(target) on \(bg.hex)")
                continue
            }
            #expect(Contrast.ratio(result.color, bg) >= target - 1e-9)
            #expect(abs(result.ratio - Contrast.ratio(result.color, bg)) < 1e-9)
            #expect(result.color.isInGamut(.sRGB))
            #expect(abs(result.distance - result.color.distance(to: fg)) < 1e-12)
            if Contrast.ratio(fg, bg) >= target {
                #expect(result.color == fg && result.distance == 0)
                continue
            }
            adjusted += 1
            // Minimal: lands on the threshold rather than overshooting.
            #expect(result.ratio < target + 0.05, "overshoot \(result.ratio) for target \(target)")
            // Hue is kept (chroma only shrinks when the gamut demands it).
            let o = fg.oklch, r = result.color.oklch
            #expect(r.c <= o.c + 1e-9)
            if r.c > 1e-3 && o.c > 1e-3 {
                #expect(ColorMath.hueDistance(r.h, o.h) < 1e-6)
            }
        }
        print("CONTRAST nearestCompliant target \(target): \(adjusted) adjusted, \(infeasible) infeasible of 400")
        #expect(adjusted > 80)
    }

    @Test("nearestCompliant picks the closer of the lighter/darker solutions")
    func nearestCompliantDirection() throws {
        // Light text on a mid-dark background moves lighter; dark text moves darker.
        let bg = hex("#4A4A4A")
        let light = try #require(Contrast.nearestCompliant(adjusting: hex("#8A8A8A"), against: bg, targetRatio: 4.5))
        #expect(light.color.oklch.l > hex("#8A8A8A").oklch.l)
        let dark = try #require(Contrast.nearestCompliant(adjusting: hex("#303030"), against: hex("#808080"), targetRatio: 4.5))
        #expect(dark.color.oklch.l < hex("#303030").oklch.l)
        // Infeasible: 21:1 is only reachable between pure black and white.
        #expect(Contrast.nearestCompliant(adjusting: hex("#FF0000"), against: hex("#777777"), targetRatio: 12) == nil)
    }

    @Test("nearestCompliant in Display P3 stays in P3")
    func nearestCompliantP3() throws {
        let fg = ColorValue(rgb: RGB(r: 0.1, g: 0.9, b: 0.2), space: .displayP3)
        let result = try #require(Contrast.nearestCompliant(adjusting: fg, against: .white, targetRatio: 4.5, space: .displayP3))
        #expect(result.color.isInGamut(.displayP3))
        #expect(result.ratio >= 4.5)
    }
}
