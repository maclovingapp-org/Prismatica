import Foundation
import Testing
import ColorEngine

@Suite("Palette analysis")
struct AnalysisTests {
    static func hues(_ hues: [Double], chroma: Double = 0.14) -> [OKLCH] {
        hues.enumerated().map { OKLCH(l: 0.35 + 0.5 * Double($0.offset) / Double(max(1, hues.count - 1)), c: chroma, h: $0.element) }
    }

    struct Classification: Sendable, CustomTestStringConvertible {
        let name: String
        let hues: [Double]
        let method: HarmonyMethod
        var testDescription: String { name }
    }

    static let classifications: [Classification] = [
        .init(name: "triadic", hues: [10, 130, 250, 12, 128], method: .triadic),
        .init(name: "complementary", hues: [30, 210, 32, 208], method: .complementary),
        .init(name: "analogous", hues: [195, 225, 255, 225], method: .analogous),
        .init(name: "monochromatic", hues: [140, 142, 139, 141, 140], method: .monochromatic),
        .init(name: "split complementary", hues: [0, 150, 210, 2, 148], method: .splitComplementary),
        .init(name: "tetradic square", hues: [0, 90, 180, 270, 2, 92], method: .tetradic),
    ]

    @Test("Obvious palettes are classified correctly", arguments: classifications)
    func classify(_ c: Classification) {
        let result = PaletteAnalyzer.classify(Self.hues(c.hues))
        #expect(result.method == c.method, "got \(String(describing: result.method)) (\(result.label))")
        #expect(result.confidence > 0.8)
        #expect(result.label == c.method.displayName)
    }

    @Test("Mostly-neutral palettes have no harmony method")
    func neutral() {
        let grays = (0..<5).map { OKLCH(l: 0.1 + 0.2 * Double($0), c: 0.005, h: Double($0) * 70) }
        let result = PaletteAnalyzer.classify(grays)
        #expect(result.method == nil)
        #expect(result.label == "Neutral")
        // One chromatic swatch among grays reads as monochromatic.
        let single = PaletteAnalyzer.classify(grays + [OKLCH(l: 0.6, c: 0.15, h: 40)])
        #expect(single.method == .monochromatic)
        #expect(abs(single.baseHue - 40) < 1e-9)
        // Scattered hues fall back to a low-confidence free-form label.
        let scattered = PaletteAnalyzer.classify(Self.hues([0, 47, 101, 163, 212, 290, 331]))
        if scattered.confidence < 0.35 { #expect(scattered.label.hasPrefix("Free-form")) }
    }

    @Test("Full analysis is internally consistent")
    func analyze() {
        let colors = palette(["#264653", "#2A9D8F", "#E9C46A", "#F4A261", "#E76F51"])
        let a = PaletteAnalyzer.analyze(colors)
        #expect(a.lightness.values.count == 5)
        #expect(a.lightness.minimum <= a.lightness.mean && a.lightness.mean <= a.lightness.maximum)
        #expect(abs(a.minimumSeparation - Stats.minimumPairwiseDistance(colors)) < 1e-12)
        #expect(a.closestPair.count == 2)
        #expect(abs(colors[a.closestPair[0]].distance(to: colors[a.closestPair[1]]) - a.minimumSeparation) < 1e-12)
        #expect(a.totalPairs == 10)
        var ready = 0
        for i in 0..<5 {
            #expect(a.contrastMatrix[i][i] == 1)
            for j in 0..<5 where j != i {
                #expect(a.contrastMatrix[i][j] == a.contrastMatrix[j][i])
                #expect(abs(a.contrastMatrix[i][j] - Contrast.ratio(colors[i], colors[j])) < 1e-12)
                if j > i && a.contrastMatrix[i][j] >= 4.5 { ready += 1 }
            }
        }
        #expect(a.textReadyPairs == ready)
        #expect(a.temperature.warm + a.temperature.cool + a.temperature.neutral == 5)
        #expect((0...1).contains(a.qualityScore))
        #expect(a.observations.count >= 4)
        #expect(a.observations.contains { $0.contains("pairs reach 4.5:1") })
        // Edge cases.
        #expect(PaletteAnalyzer.analyze([]).totalPairs == 0)
        let one = PaletteAnalyzer.analyze([hex("#FF0000")])
        #expect(one.qualityScore == 0 && one.minimumSeparation == 0)
        let twins = PaletteAnalyzer.analyze([hex("#FF0000"), hex("#FE0101")])
        #expect(twins.observations.contains { $0.contains("nearly identical") })
    }

    @Test("Temperature labels")
    func temperatureLabels() {
        #expect(PaletteAnalyzer.analyze(palette(["#E76F51", "#F4A261", "#E9C46A"])).temperature.label == "Warm")
        #expect(PaletteAnalyzer.analyze(palette(["#1D4ED8", "#0B3954", "#88C0D0"])).temperature.label == "Cool")
        let grays = PaletteAnalyzer.analyze(palette(["#111111", "#777777", "#EEEEEE"]))
        #expect(grays.temperature.neutral == 3 && grays.temperature.label == "Balanced temperature")
    }
}

@Suite("Palette similarity and hue families")
struct SimilarityTests {
    @Test("Distance is zero for identical palettes, symmetric and order-insensitive")
    func similarity() {
        var rng = SeededGenerator(seed: 700)
        for _ in 0..<200 {
            let a = (0..<(2 + rng.int(below: 8))).map { _ in rng.srgbColor() }
            let b = (0..<(2 + rng.int(below: 8))).map { _ in rng.srgbColor() }
            #expect(PaletteSimilarity.distance(a, a) == 0)
            #expect(PaletteSimilarity.distance(a, a.reversed()) == 0)
            #expect(abs(PaletteSimilarity.distance(a, b) - PaletteSimilarity.distance(b, a)) < 1e-12)
            #expect(PaletteSimilarity.distance(a, b) >= 0)
            // A superset with duplicates of the same colors is still distance 0.
            #expect(PaletteSimilarity.distance(a, a + a) == 0)
        }
        #expect(PaletteSimilarity.distance([], [hex("#FFFFFF")]) == .infinity)
        let near = PaletteSimilarity.distance(palette(["#FF0000", "#00FF00"]), palette(["#FE0000", "#00FE00"]))
        let far = PaletteSimilarity.distance(palette(["#FF0000", "#00FF00"]), palette(["#0000FF", "#FFFF00"]))
        #expect(near < 0.01 && far > 0.2)
    }

    @Test("Hue families of reference colors", arguments: [
        ("#FF0000", HueFamily.red), ("#FFA500", .orange), ("#FFFF00", .yellow), ("#00FF00", .green),
        ("#00FFFF", .teal), ("#0000FF", .blue), ("#8000FF", .purple), ("#FF00FF", .pink), ("#FF69B4", .pink),
        ("#808080", .neutral), ("#F5F5F5", .neutral),
    ])
    func hueFamilies(hexString: String, family: HueFamily) {
        #expect(HueFamily.classify(hex(hexString)) == family)
    }

    @Test("Representatives classify into their own family")
    func representatives() {
        for family in HueFamily.allCases {
            #expect(HueFamily.classify(family.representative) == family)
        }
        #expect(PaletteSimilarity.hueFamilies(palette(["#FF0000", "#FE0000", "#0000FF", "#777777"])) == [.red, .blue, .neutral])
    }
}

@Suite("Color naming")
struct ColorNamingTests {
    @Test("Pure CSS colors get their CSS names", arguments: [
        ("#FF0000", "Red"), ("#0000FF", "Blue"), ("#00FF00", "Lime"), ("#008000", "Green"),
        ("#FFFF00", "Yellow"), ("#00FFFF", "Aqua"), ("#FF00FF", "Magenta"), ("#FFFFFF", "White"),
        ("#000000", "Black"), ("#808080", "Gray"), ("#FFA500", "Orange"), ("#800080", "Purple"),
        ("#FFC0CB", "Pink"), ("#A52A2A", "Brown"), ("#000080", "Navy"), ("#008080", "Teal"),
    ])
    func cssNames(hexString: String, name: String) {
        #expect(ColorNaming.name(for: hex(hexString)) == name)
    }

    @Test("Every dictionary entry names itself (no unreachable entries)")
    func entriesNameThemselves() {
        var seen: [String: String] = [:]
        for entry in ColorNaming.entries {
            // Two names for the same hex (none expected) would make one unreachable.
            #expect(seen[entry.color.hex] == nil, "\(entry.name) duplicates \(seen[entry.color.hex] ?? "")")
            seen[entry.color.hex] = entry.name
            #expect(ColorNaming.name(for: entry.color) == entry.name)
        }
        #expect(ColorNaming.entries.count > 200)
    }

    @Test("A muted teal gets a teal name, not a gray")
    func mutedTeal() {
        // Reported 2026-12-23: #7FB7BE was named "Dark Gray".
        let name = ColorNaming.name(for: hex("#7FB7BE"))
        #expect(name == "Dusty Teal")
    }

    @Test("Tinted colors never get a neutral name")
    func tintedColorsAvoidGrays() {
        let neutralNames = Set(ColorNaming.entries.filter { $0.color.oklch.c < ColorNaming.neutralEntryChroma }.map(\.name))
        #expect(neutralNames.contains("Dark Gray") && neutralNames.contains("Gray") && neutralNames.contains("White"))
        var checked = 0
        for r in stride(from: 0, through: 255, by: 15) {
            for g in stride(from: 0, through: 255, by: 15) {
                for b in stride(from: 0, through: 255, by: 15) {
                    let color = ColorValue(r8: r, g8: g, b8: b)
                    guard color.oklch.c >= OKLCH.nearNeutralThreshold else { continue }
                    checked += 1
                    let name = ColorNaming.name(for: color)
                    #expect(!neutralNames.contains(name), "\(color.hex) was named \(name)")
                }
            }
        }
        #expect(checked > 3000)
        // Grays still get gray names.
        #expect(ColorNaming.name(for: hex("#A9A9A9")) == "Dark Gray")
        #expect(ColorNaming.name(for: hex("#ABACAA")) == "Dark Gray")
    }

    @Test("Near misses and nearest lists")
    func nearMisses() {
        #expect(ColorNaming.name(for: hex("#FE0101")) == "Red")
        #expect(ColorNaming.name(for: hex("#FEFEFE")) == "White")
        let nearest = ColorNaming.nearest(to: hex("#FF0000"), count: 5)
        #expect(nearest.count == 5 && nearest.first?.name == "Red")
        let distances = nearest.map { $0.color.distance(to: hex("#FF0000")) }
        #expect(distances == distances.sorted())
        // Out-of-gamut colors still get a name.
        #expect(!ColorNaming.name(for: ColorValue(rgb: RGB(r: 0, g: 1, b: 0), space: .displayP3)).isEmpty)
    }
}
