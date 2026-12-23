import Foundation
import Testing
import ColorEngine

@Suite("Color-vision deficiency simulation")
struct ColorVisionSimulationTests {
    @Test("Simulations are deterministic and stay inside sRGB", arguments: ColorVisionDeficiency.allCases)
    func deterministicAndInGamut(deficiency: ColorVisionDeficiency) {
        var rng = SeededGenerator(seed: 300)
        for _ in 0..<1500 {
            // Includes out-of-gamut inputs, which are mapped first.
            let color = rng.chance(0.3) ? rng.wideOKLCH(maxChroma: 0.37) : rng.srgbColor()
            for severity in [0.25, 0.6, 1.0] {
                let a = deficiency.simulate(color, severity: severity)
                let b = deficiency.simulate(color, severity: severity)
                #expect(a == b)
                #expect(a.isInGamut(.sRGB))
                #expect(a.isFinite)
            }
        }
        let translucent = hex("#FF0000").with(alpha: 0.4)
        #expect(deficiency.simulate(translucent).alpha == 0.4)
    }

    @Test("Grays stay gray under every simulation", arguments: ColorVisionDeficiency.allCases)
    func graysMapToGrays(deficiency: ColorVisionDeficiency) {
        for level in 0...255 {
            let gray = ColorValue(r8: level, g8: level, b8: level)
            let simulated = deficiency.simulate(gray)
            #expect(simulated.oklch.c < 5e-4, "gray \(level) → chroma \(simulated.oklch.c)")
            #expect(abs(simulated.oklch.l - gray.oklch.l) < 2e-3)
        }
    }

    @Test("Achromatopsia removes all chroma and keeps luminance")
    func achromatopsia() {
        var rng = SeededGenerator(seed: 301)
        for _ in 0..<2000 {
            let color = rng.srgbColor()
            let simulated = ColorVisionDeficiency.achromatopsia.simulate(color)
            #expect(simulated.oklch.c < 1e-6)
            #expect(abs(Contrast.relativeLuminance(simulated) - Contrast.relativeLuminance(color)) < 1e-9)
        }
    }

    @Test("Severity 0 is the identity; severity is monotone for a red/green pair")
    func severity() {
        var rng = SeededGenerator(seed: 302)
        for _ in 0..<500 {
            let color = rng.srgbColor()
            for d in ColorVisionDeficiency.allCases {
                #expect(d.simulate(color, severity: 0).distance(to: color) < 1e-9)
            }
        }
        let red = hex("#D62728"), green = hex("#2CA02C")
        var previous = Double.infinity
        for step in 0...10 {
            let s = Double(step) / 10
            let d = ColorVisionDeficiency.deuteranopia
            let distance = d.simulate(red, severity: s).distance(to: d.simulate(green, severity: s))
            #expect(distance <= previous + 1e-9)
            previous = distance
        }
    }

    static let redGreenPairs: [(String, String)] = [
        ("#D62728", "#2CA02C"), ("#FF0000", "#00A000"), ("#E53935", "#43A047"), ("#C62828", "#558B2F"),
    ]

    @Test("Red/green pairs collapse far more under deuteranopia than under tritanopia")
    func redGreenCollapse() {
        for (a, b) in Self.redGreenPairs {
            let ca = hex(a), cb = hex(b)
            let normal = ca.distance(to: cb)
            let deutan = ColorVisionDeficiency.deuteranopia.simulate(ca).distance(to: ColorVisionDeficiency.deuteranopia.simulate(cb))
            let protan = ColorVisionDeficiency.protanopia.simulate(ca).distance(to: ColorVisionDeficiency.protanopia.simulate(cb))
            let tritan = ColorVisionDeficiency.tritanopia.simulate(ca).distance(to: ColorVisionDeficiency.tritanopia.simulate(cb))
            #expect(deutan < tritan / 3, "\(a)/\(b): deutan \(deutan) tritan \(tritan)")
            #expect(protan < tritan, "\(a)/\(b)")
            #expect(deutan < normal * 0.25)
            #expect(tritan > normal * 0.75)
        }
    }

    @Test("Blue/yellow-ish pairs collapse more under tritanopia than deuteranopia")
    func tritanCollapse() {
        // Tritan confusion line: blue vs. green-teal.
        let a = hex("#3F7FBF"), b = hex("#3FA07F")
        let tritan = ColorVisionDeficiency.tritanopia.simulate(a).distance(to: ColorVisionDeficiency.tritanopia.simulate(b))
        let deutan = ColorVisionDeficiency.deuteranopia.simulate(a).distance(to: ColorVisionDeficiency.deuteranopia.simulate(b))
        #expect(tritan < deutan)
    }
}

@Suite("Color-vision robustness score")
struct ColorVisionRobustnessTests {
    static let confusable = palette(["#D32F2F", "#388E3C", "#F57C00", "#7CB342"])
    /// Okabe & Ito's CVD-safe palette.
    static let okabeIto = palette(["#E69F00", "#56B4E9", "#009E73", "#F0E442", "#0072B2", "#D55E00", "#CC79A7", "#000000"])

    @Test("A red/green palette scores below a CVD-safe palette")
    func confusableVersusRobust() {
        let bad = ColorVisionRobustness.evaluate(Self.confusable)
        let good = ColorVisionRobustness.evaluate(Self.okabeIto)
        #expect(bad.score < good.score)
        #expect(good.score >= 95)
        #expect(bad.score < 90)
        #expect(!bad.confusedPairs.isEmpty)
        #expect(good.confusedPairs.isEmpty)
        // The red (0) and green (1) pair is reported, under a red-green deficiency.
        #expect(bad.confusedPairs.contains { $0.first == 0 && $0.second == 1 && $0.deficiency != .tritanopia })
        for pair in bad.confusedPairs {
            #expect(pair.simulatedDistance < ColorVisionRobustness.confusionThreshold)
            #expect(pair.normalDistance >= ColorVisionRobustness.confusionThreshold)
        }
        #expect(Set(bad.worstDistance.keys) == [.protanopia, .deuteranopia, .tritanopia])
    }

    @Test("Scores are bounded; trivial and already-similar inputs are not penalized")
    func edgeCases() {
        #expect(ColorVisionRobustness.evaluate([]).score == 100)
        #expect(ColorVisionRobustness.evaluate([hex("#FF0000")]).score == 100)
        // Near-identical pairs are a separation problem, not a CVD problem.
        let twins = ColorVisionRobustness.evaluate([hex("#FF0000"), hex("#FE0101")])
        #expect(twins.score == 100 && twins.confusedPairs.isEmpty)
        var rng = SeededGenerator(seed: 310)
        for _ in 0..<200 {
            let colors = (0..<(2 + rng.int(below: 7))).map { _ in rng.srgbColor() }
            let r = ColorVisionRobustness.evaluate(colors)
            #expect(r.score >= 0 && r.score <= 100)
        }
    }

    @Test("Importance weighting emphasizes important pairs")
    func importance() {
        let colors = Self.confusable
        let base = ColorVisionRobustness.evaluate(colors)
        let emphasized = ColorVisionRobustness.evaluate(colors) { i, j in (i, j) == (0, 1) ? 5 : 1 }
        #expect(emphasized.score < base.score)
        #expect(emphasized.confusedPairs.first.map { ($0.first, $0.second) } ?? (-1, -1) == (0, 1))
    }
}
