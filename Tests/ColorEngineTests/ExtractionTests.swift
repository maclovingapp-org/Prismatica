import Foundation
import Testing
import ColorEngine

/// Synthetic "images": weighted mixtures of colors with a little deterministic
/// per-pixel noise, laid out at random positions.
enum SyntheticImage {
    static func samples(_ spec: [(color: ColorValue, count: Int)], noise: Double = 0.006,
                        weight: Double = 1, seed: UInt64 = 1) -> [PixelSample] {
        var rng = SeededGenerator(seed: seed)
        var out: [PixelSample] = []
        for (color, count) in spec {
            for _ in 0..<count {
                let lab = OKLab(l: color.lab.l + rng.uniform(-noise...noise),
                                a: color.lab.a + rng.uniform(-noise...noise),
                                b: color.lab.b + rng.uniform(-noise...noise))
                out.append(PixelSample(lab: lab, weight: weight, x: rng.unit(), y: rng.unit()))
            }
        }
        return out
    }

    static func options(count: Int, gamut: RGBSpace = .sRGB) -> ExtractionOptions {
        var o = ExtractionOptions()
        o.count = count
        o.gamut = gamut
        return o
    }

    static let accents = palette(["#E63946", "#1D4ED8", "#F4B400"])
    static let rich = palette(["#E63946", "#1D4ED8", "#F4B400", "#2A9D8F", "#6A4C93", "#F1FAEE", "#1D3557", "#FF7F50"])
}

func nearest(_ color: ColorValue, in colors: [ColorValue]) -> Double {
    colors.map { $0.distance(to: color) }.min() ?? .infinity
}

@Suite("Color extraction")
struct ExtractionTests {
    @Test("Identical input gives identical output")
    func deterministic() throws {
        let samples = SyntheticImage.samples(SyntheticImage.rich.map { ($0, 400) })
        let a = try ColorExtractor.extract(samples: samples, options: SyntheticImage.options(count: 6))
        let b = try ColorExtractor.extract(samples: samples, options: SyntheticImage.options(count: 6))
        #expect(a == b)
        #expect(a.colors.map(\.color) == b.colors.map(\.color))
        #expect(a.candidates.map(\.color) == b.candidates.map(\.color))
        // A different k-means seed may pick differently but stays well-formed.
        var other = SyntheticImage.options(count: 6)
        other.seed = 99
        #expect(try ColorExtractor.extract(samples: samples, options: other).colors.count == 6)
    }

    @Test("A dominant background does not crowd out small saturated accents")
    func dominantBackground() throws {
        let background = hex("#F2EFE6")
        let spec: [(color: ColorValue, count: Int)] = [(background, 9000)] + SyntheticImage.accents.map { ($0, 330) }
        let result = try ColorExtractor.extract(samples: SyntheticImage.samples(spec), options: SyntheticImage.options(count: 4))
        let colors = result.colors.map(\.color)
        #expect(colors.count == 4)
        #expect(nearest(background, in: colors) < 0.03)
        for accent in SyntheticImage.accents {
            #expect(nearest(accent, in: colors) < 0.04, "accent \(accent.hex) missing from \(colors.map(\.hex))")
        }
        // Populations reflect area: the background dominates the candidates.
        let top = try #require(result.candidates.first)
        #expect(top.color.distance(to: background) < 0.03)
        #expect(top.population > 0.8)
    }

    @Test("Monochrome input yields a lightness range")
    func monochrome() throws {
        let blue = hex("#3366CC")
        let result = try ColorExtractor.extract(samples: SyntheticImage.samples([(blue, 5000)], noise: 0.002),
                                                options: SyntheticImage.options(count: 5))
        let colors = result.colors.map(\.color)
        #expect(colors.count == 5)
        #expect(nearest(blue, in: colors) < 0.02)
        let ls = colors.map(\.oklch.l)
        #expect((ls.max() ?? 0) - (ls.min() ?? 0) > 0.3, "lightness \(ls)")
        #expect(Stats.minimumPairwiseDistance(colors) >= 0.03)
        // Synthesized fills stay on the source hue.
        for c in colors where c.oklch.c > 0.03 {
            #expect(ColorMath.hueDistance(c.oklch.h, blue.oklch.h) < 10)
        }
    }

    @Test("Tiny low-chroma noise clusters are dropped; saturated specks are kept")
    func noise() throws {
        let main = palette(["#264653", "#E9C46A", "#F4F1DE"])
        let grayNoise = hex("#8A8A80")
        let saturatedSpeck = hex("#FF00AA")
        var spec: [(color: ColorValue, count: Int)] = main.map { ($0, 3000) }
        spec.append((grayNoise, 10))      // 0.1 % of weight, below noiseShare 0.4 %
        spec.append((saturatedSpeck, 10)) // same size, but chroma > 0.12
        let result = try ColorExtractor.extract(samples: SyntheticImage.samples(spec), options: SyntheticImage.options(count: 3))
        let candidates = result.candidates.map(\.color)
        #expect(nearest(grayNoise, in: candidates) > 0.03, "gray noise survived: \(candidates.map(\.hex))")
        #expect(nearest(saturatedSpeck, in: candidates) < 0.04)
        for c in main { #expect(nearest(c, in: result.colors.map(\.color)) < 0.03) }
    }

    @Test("Excluded colors are removed")
    func excluded() throws {
        let samples = SyntheticImage.samples(SyntheticImage.rich.map { ($0, 400) })
        let excluded = [SyntheticImage.rich[0], SyntheticImage.rich[3]]
        let result = try ColorExtractor.extract(samples: samples, options: SyntheticImage.options(count: 5), excluded: excluded)
        for e in excluded {
            #expect(nearest(e, in: result.candidates.map(\.color)) >= 0.02)
            #expect(nearest(e, in: result.colors.map(\.color)) >= 0.02)
        }
        #expect(result.colors.count == 5)
    }

    @Test("Pinned colors are included first, exactly")
    func pinned() throws {
        let samples = SyntheticImage.samples(SyntheticImage.rich.map { ($0, 400) })
        let pins = [hex("#00FF7F"), ColorValue(rgb: RGB(r: 0, g: 1, b: 0), space: .displayP3)]
        let result = try ColorExtractor.extract(samples: samples, options: SyntheticImage.options(count: 5), pinned: pins)
        #expect(result.colors.count == 5)
        #expect(Array(result.colors.prefix(2).map(\.color)) == pins)
        #expect(result.colors.prefix(2).allSatisfy { $0.population == 0 && $0.position == nil })
        // Pinning more colors than requested returns just the pins.
        let many = try ColorExtractor.extract(samples: samples, options: SyntheticImage.options(count: 2), pinned: pins + [hex("#123456")])
        #expect(many.colors.map(\.color) == pins + [hex("#123456")])
        // No samples: pins only.
        let empty = try ColorExtractor.extract(samples: [], options: SyntheticImage.options(count: 4), pinned: pins)
        #expect(empty.colors.map(\.color) == pins)
        #expect(try ColorExtractor.extract(samples: [], options: SyntheticImage.options(count: 4)).colors.isEmpty)
    }

    @Test("The requested count is honored when the image has enough colors", arguments: Array(2...8))
    func countHonored(count: Int) throws {
        let samples = SyntheticImage.samples(SyntheticImage.rich.map { ($0, 300) })
        let result = try ColorExtractor.extract(samples: samples, options: SyntheticImage.options(count: count))
        #expect(result.colors.count == count)
        #expect(Set(result.colors.map(\.color.hex)).count == count)
        #expect(Stats.minimumPairwiseDistance(result.colors.map(\.color)) > 0.03)
        if count == 8 {
            for c in SyntheticImage.rich { #expect(nearest(c, in: result.colors.map(\.color)) < 0.04) }
        }
    }

    @Test("Zero-weight (transparent) and non-finite samples are ignored")
    func zeroWeight() throws {
        var samples = SyntheticImage.samples(SyntheticImage.accents.map { ($0, 500) })
        let magenta = hex("#FF00FF")
        samples += SyntheticImage.samples([(magenta, 20_000)], weight: 0, seed: 2)
        samples.append(PixelSample(lab: OKLab(l: .nan, a: 0, b: 0), weight: 1, x: 0, y: 0))
        samples.append(PixelSample(lab: OKLab(l: .infinity, a: 0, b: 0), weight: 1, x: 0, y: 0))
        let result = try ColorExtractor.extract(samples: samples, options: SyntheticImage.options(count: 3))
        #expect(nearest(magenta, in: result.candidates.map(\.color)) > 0.1)
        for accent in SyntheticImage.accents { #expect(nearest(accent, in: result.colors.map(\.color)) < 0.04) }
        // Only transparent pixels: nothing to extract.
        let transparent = SyntheticImage.samples([(magenta, 100)], weight: 0)
        #expect(try ColorExtractor.extract(samples: transparent, options: SyntheticImage.options(count: 3)).colors.isEmpty)
    }

    @Test("Results are in the requested gamut, with sane populations", arguments: RGBSpace.allCases)
    func inGamut(space: RGBSpace) throws {
        // Wide-gamut source pixels (P3 primaries) plus sRGB colors.
        let p3 = [RGB(r: 1, g: 0, b: 0), RGB(r: 0, g: 1, b: 0), RGB(r: 0, g: 0, b: 1)].map { ColorValue(rgb: $0, space: .displayP3) }
        let samples = SyntheticImage.samples((p3 + SyntheticImage.rich).map { ($0, 300) })
        var options = SyntheticImage.options(count: 8, gamut: space)
        options.chromaAdjustment = 1
        options.contrastAdjustment = 1
        let result = try ColorExtractor.extract(samples: samples, options: options)
        #expect(result.colors.count == 8)
        for c in result.colors.map(\.color) + result.candidates.map(\.color) {
            #expect(c.isInGamut(space), "\(c) not in \(space)")
            #expect(c.isFinite)
        }
        let populations = result.candidates.map(\.population)
        #expect(populations == populations.sorted(by: >))
        // Shares of the total weight; noise clusters that were dropped account for the rest.
        let total = populations.reduce(0, +)
        #expect(total <= 1 + 1e-9 && total > 0.95)
    }

    @Test("Cancellation throws")
    func cancellation() {
        let samples = SyntheticImage.samples(SyntheticImage.rich.map { ($0, 100) })
        #expect(throws: CancellationError.self) {
            try ColorExtractor.extract(samples: samples, options: SyntheticImage.options(count: 4), isCancelled: { true })
        }
    }
}

@Suite("Extraction with pinned colors")
struct PinnedExtractionTests {
    @Test("A pinned color is not repeated by the cluster it came from")
    func pinnedNotDuplicated() throws {
        let background = ColorValue(hex: "#F4EBDC") ?? .white
        let accent = ColorValue(hex: "#E76F51") ?? .black
        var samples: [PixelSample] = []
        for i in 0..<4000 {
            let color: ColorValue = i % 10 == 0 ? accent : background
            let x = Double(i % 64) / 64
            let y = Double(i / 64) / 64
            samples.append(PixelSample(lab: color.lab, weight: 1, x: x, y: y))
        }
        var options = ExtractionOptions()
        options.count = 4
        let result = try ColorExtractor.extract(samples: samples, options: options, pinned: [background])
        let nearBackground = result.colors.filter { $0.color.distance(to: background) < 0.035 }
        let hexes: [String] = result.colors.map { $0.color.hex }
        #expect(nearBackground.count == 1, "\(hexes)")
        #expect(result.colors.count == 4)
    }
}
