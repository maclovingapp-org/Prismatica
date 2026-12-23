import Foundation
import Testing
import ColorEngine

@Suite("Conversions — reference values")
struct ConversionReferenceTests {
    struct OKLCHReference: Sendable, CustomTestStringConvertible {
        let hex: String
        let l: Double
        let c: Double
        let h: Double
        var testDescription: String { hex }
    }

    // CSS Color 4 / colorjs.io reference values for the sRGB primaries and
    // secondaries (oklch(L C h)).
    static let oklchReferences: [OKLCHReference] = [
        .init(hex: "#FF0000", l: 0.62796, c: 0.25768, h: 29.2339),
        .init(hex: "#00FF00", l: 0.86644, c: 0.29483, h: 142.4953),
        .init(hex: "#0000FF", l: 0.45201, c: 0.31321, h: 264.0520),
        .init(hex: "#FFFF00", l: 0.96798, c: 0.21101, h: 109.7692),
        .init(hex: "#00FFFF", l: 0.90540, c: 0.15455, h: 194.7690),
        .init(hex: "#FF00FF", l: 0.70167, c: 0.32249, h: 328.3634),
    ]

    @Test("sRGB primaries/secondaries match published OKLCH", arguments: oklchReferences)
    func primariesMatchPublishedOKLCH(_ ref: OKLCHReference) {
        let lch = hex(ref.hex).oklch
        #expect(abs(lch.l - ref.l) < 5e-5)
        #expect(abs(lch.c - ref.c) < 5e-5)
        #expect(ColorMath.hueDistance(lch.h, ref.h) < 0.01)
    }

    @Test("White is L=1 with no chroma; black is L=0; grays are achromatic")
    func achromaticReferences() {
        let white = ColorValue.white.oklch
        #expect(abs(white.l - 1) < 1e-9)
        #expect(white.c < 1e-9)
        #expect(white.isAchromatic)
        let black = ColorValue.black.oklch
        #expect(abs(black.l) < 1e-9)
        #expect(black.c < 1e-9)
        for level in stride(from: 0, through: 255, by: 17) {
            let gray = ColorValue(r8: level, g8: level, b8: level).oklch
            #expect(gray.c < 1e-6, "gray \(level) has chroma \(gray.c)")
        }
        // Mid gray #808080 → oklch(0.59987 0 none).
        #expect(abs(hex("#808080").oklch.l - 0.59987) < 5e-5)
    }

    @Test("Ottosson's published XYZ → OKLab table")
    func ottossonTable() {
        // https://bottosson.github.io/posts/oklab/ ("Table of example XYZ and OKLab pairs").
        // CSS Color 4 re-derived M1 for exact D65, so agreement is to ~3 decimals.
        let table: [((Double, Double, Double), (Double, Double, Double))] = [
            ((0.950, 1.000, 1.089), (1.000, 0.000, 0.000)),
            ((1.000, 0.000, 0.000), (0.450, 1.236, -0.014)),
            ((0.000, 1.000, 0.000), (0.922, -0.671, 0.263)),
            ((0.000, 0.000, 1.000), (0.153, -1.415, -0.449)),
        ]
        for (xyz, expected) in table {
            let lab = ColorValue(xyz: XYZ(x: xyz.0, y: xyz.1, z: xyz.2)).lab
            #expect(abs(lab.l - expected.0) < 2e-3, "L for \(xyz)")
            #expect(abs(lab.a - expected.1) < 2e-3, "a for \(xyz)")
            // Ottosson lists b = −0.014 for X; the CSS matrices give −0.019.
            #expect(abs(lab.b - expected.2) < 6e-3, "b for \(xyz)")
        }
    }

    struct HSLReference: Sendable, CustomTestStringConvertible {
        let hex: String
        let hsl: (Double, Double, Double)
        let hsv: (Double, Double, Double)
        var testDescription: String { hex }
    }

    static let cylindricalReferences: [HSLReference] = [
        .init(hex: "#FF0000", hsl: (0, 1, 0.5), hsv: (0, 1, 1)),
        .init(hex: "#00FF00", hsl: (120, 1, 0.5), hsv: (120, 1, 1)),
        .init(hex: "#0000FF", hsl: (240, 1, 0.5), hsv: (240, 1, 1)),
        .init(hex: "#008080", hsl: (180, 1, 128.0 / 510), hsv: (180, 1, 128.0 / 255)),
        .init(hex: "#FFA500", hsl: (38.8235, 1, 0.5), hsv: (38.8235, 1, 1)),
        .init(hex: "#663399", hsl: (270, 0.5, 0.4), hsv: (270, 2.0 / 3, 0.6)),
        .init(hex: "#808080", hsl: (0, 0, 128.0 / 255), hsv: (0, 0, 128.0 / 255)),
        .init(hex: "#FFFFFF", hsl: (0, 0, 1), hsv: (0, 0, 1)),
        .init(hex: "#000000", hsl: (0, 0, 0), hsv: (0, 0, 0)),
    ]

    @Test("HSL and HSV of known colors", arguments: cylindricalReferences)
    func cylindricalModels(_ ref: HSLReference) {
        let color = hex(ref.hex)
        let hsl = color.hsl, hsv = color.hsv
        #expect(ColorMath.hueDistance(hsl.h, ref.hsl.0) < 1e-3)
        #expect(abs(hsl.s - ref.hsl.1) < 1e-4)
        #expect(abs(hsl.l - ref.hsl.2) < 1e-4)
        #expect(ColorMath.hueDistance(hsv.h, ref.hsv.0) < 1e-3)
        #expect(abs(hsv.s - ref.hsv.1) < 1e-4)
        #expect(abs(hsv.v - ref.hsv.2) < 1e-4)
        // And back.
        #expect(ColorValue(hsl: HSL(h: ref.hsl.0, s: ref.hsl.1, l: ref.hsl.2)).hex == ref.hex)
        #expect(ColorValue(hsv: HSV(h: ref.hsv.0, s: ref.hsv.1, v: ref.hsv.2)).hex == ref.hex)
    }

    @Test("Hex parsing of 3/4/6/8-digit forms")
    func hexParsing() throws {
        let short = try #require(ColorSpaces.parseHex("#F80"))
        #expect(short.rgb == RGB(r: 1, g: 0x88 / 255.0, b: 0))
        #expect(short.alpha == 1)

        let shortAlpha = try #require(ColorSpaces.parseHex("#F808"))
        #expect(shortAlpha.rgb == RGB(r: 1, g: 0x88 / 255.0, b: 0))
        #expect(shortAlpha.alpha == 0x88 / 255.0)

        let long = try #require(ColorSpaces.parseHex("#1E88E5"))
        #expect(long.rgb == RGB(r: 0x1E / 255.0, g: 0x88 / 255.0, b: 0xE5 / 255.0))
        #expect(long.alpha == 1)

        let longAlpha = try #require(ColorSpaces.parseHex("#1E88E580"))
        #expect(longAlpha.rgb == RGB(r: 0x1E / 255.0, g: 0x88 / 255.0, b: 0xE5 / 255.0))
        #expect(longAlpha.alpha == 0x80 / 255.0)

        // Optional '#', 0x prefix, lowercase, surrounding whitespace.
        for variant in ["1e88e5", "0x1E88E5", "0X1e88e5", "  #1e88e5\n", "#1E88e5"] {
            #expect(ColorSpaces.parseHex(variant)?.rgb == long.rgb, "\(variant)")
        }
        #expect(ColorValue(hex: "#1e88e5")?.hex == "#1E88E5")
        #expect(ColorValue(hex: "#1E88E580")?.hexWithAlpha == "#1E88E580")
        #expect(ColorValue(hex: "#1E88E5")?.hexWithAlpha == "#1E88E5")
    }

    @Test("Invalid hex strings are rejected", arguments: [
        "", "#", "#1", "#12", "#12345", "#1234567", "#123456789", "#GGG", "#12345G", "##FFF",
        "#FF 00 00", "FFF FFF", "#-12345", "+FFFFFF", "#ＦＦＦ", "0x", "#FFFFFFFFFF",
    ])
    func invalidHex(_ input: String) {
        #expect(ColorSpaces.parseHex(input) == nil)
        #expect(ColorValue(hex: input) == nil)
    }

    @Test("Display P3 primaries lie outside sRGB")
    func displayP3Primaries() {
        let primaries = [RGB(r: 1, g: 0, b: 0), RGB(r: 0, g: 1, b: 0), RGB(r: 0, g: 0, b: 1)]
        for rgb in primaries {
            let color = ColorValue(rgb: rgb, space: .displayP3)
            #expect(!color.isInGamut(.sRGB))
            #expect(color.isInGamut(.displayP3))
            #expect(color.containingGamut == .displayP3)
            #expect(color.authoredSpace == .displayP3)
            #expect(color.displayP3.maxDifference(rgb) < 1e-9)
        }
        // color(display-p3 1 0 0) → oklch(0.64857 0.29949 28.958)
        let p3Red = ColorValue(rgb: RGB(r: 1, g: 0, b: 0), space: .displayP3).oklch
        #expect(abs(p3Red.l - 0.64857) < 5e-5)
        #expect(abs(p3Red.c - 0.29949) < 5e-5)
        #expect(ColorMath.hueDistance(p3Red.h, 28.958) < 0.01)
        // sRGB red expressed in Display P3: color(display-p3 0.9175 0.2003 0.1386).
        let srgbRedInP3 = hex("#FF0000").displayP3
        #expect(srgbRedInP3.maxDifference(RGB(r: 0.91749, g: 0.20029, b: 0.13856)) < 5e-5)
        // Colors far outside Display P3 have no containing gamut.
        #expect(oklch(0.7, 0.45, 150).containingGamut == nil)
    }

    @Test("CIE Lab (D50) reference values")
    func cieLabReferences() {
        // CSS Color 4: sRGB red = lab(54.29 80.80 69.89) (Bradford-adapted D50).
        let red = ColorSpaces.cieLab(from: hex("#FF0000"))
        #expect(abs(red.l - 54.29) < 0.01)
        #expect(abs(red.a - 80.80) < 0.02)
        #expect(abs(red.b - 69.89) < 0.02)
        let white = ColorSpaces.cieLab(from: .white)
        #expect(abs(white.l - 100) < 1e-6)
        #expect(abs(white.a) < 1e-6)
        #expect(abs(white.b) < 1e-6)
        let black = ColorSpaces.cieLab(from: .black)
        #expect(abs(black.l) < 1e-9)
    }

    @Test("Conversion matrices are mutual inverses")
    func matrixInverses() {
        let pairs: [(String, ColorMath.Matrix3, ColorMath.Matrix3)] = [
            ("sRGB/XYZ", ColorMath.linearSRGBToXYZ, ColorMath.xyzToLinearSRGB),
            ("P3/XYZ", ColorMath.linearP3ToXYZ, ColorMath.xyzToLinearP3),
            ("XYZ/LMS", ColorMath.xyzToLMS, ColorMath.lmsToXYZ),
            ("LMS'/OKLab", ColorMath.lmsPrimeToOKLab, ColorMath.okLabToLMSPrime),
            ("D65/D50", ColorMath.d65ToD50, ColorMath.d50ToD65),
            ("sRGB/LMS", ColorMath.linearSRGBToLMS, ColorMath.lmsToLinearSRGB),
            ("P3/LMS", ColorMath.linearP3ToLMS, ColorMath.lmsToLinearP3),
        ]
        for (name, a, b) in pairs {
            let product = (a * b).m
            let identity = ColorMath.Matrix3.identity.m
            let error = zip(product, identity).map { abs($0 - $1) }.max() ?? 0
            #expect(error < 1e-7, "\(name) inverse error \(error)")
        }
    }

    @Test("sRGB transfer function: inverse, continuous and sign-preserving")
    func transferFunction() {
        for i in 0...1000 {
            let v = Double(i) / 1000
            #expect(abs(ColorMath.encodeSRGB(ColorMath.decodeSRGB(v)) - v) < 1e-12)
            #expect(ColorMath.decodeSRGB(-v) == -ColorMath.decodeSRGB(v))
        }
        // The two branches meet at the threshold (piecewise continuity).
        let below = ColorMath.decodeSRGB(0.04045)
        let above = ColorMath.decodeSRGB(0.04045 + 1e-12)
        #expect(abs(below - above) < 1e-7)
        #expect(ColorMath.decodeSRGB(1) == 1)
        #expect(ColorMath.encodeSRGB(0) == 0)
    }
}

@Suite("Conversions — randomized round trips")
struct ConversionPropertyTests {
    static let samples = 5000

    @Test("sRGB → OKLab → sRGB", arguments: [UInt64(1), 2, 3])
    func srgbRoundTrip(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        var worst = 0.0
        for _ in 0..<Self.samples {
            let rgb = rng.rgb()
            let back = ColorValue(rgb: rgb, space: .sRGB).srgb
            worst = max(worst, back.maxDifference(rgb))
        }
        #expect(worst < 1e-9, "worst channel error \(worst)")
    }

    @Test("Display P3 → OKLab → Display P3", arguments: [UInt64(4), 5])
    func p3RoundTrip(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        var worst = 0.0
        for _ in 0..<Self.samples {
            let rgb = rng.rgb()
            let color = ColorValue(rgb: rgb, space: .displayP3)
            worst = max(worst, color.displayP3.maxDifference(rgb))
            #expect(color.isInGamut(.displayP3))
        }
        #expect(worst < 1e-9, "worst channel error \(worst)")
    }

    @Test("sRGB → P3 → sRGB via linear light is exact for in-gamut colors")
    func crossSpace() {
        var rng = SeededGenerator(seed: 6)
        for _ in 0..<Self.samples {
            let rgb = rng.rgb()
            let viaP3 = ColorValue(rgb: ColorValue(rgb: rgb).displayP3, space: .displayP3)
            #expect(viaP3.srgb.maxDifference(rgb) < 1e-9)
            // Every sRGB color is inside Display P3.
            #expect(ColorValue(rgb: rgb).isInGamut(.displayP3))
        }
    }

    @Test("HSL and HSV round trips")
    func cylindricalRoundTrips() {
        var rng = SeededGenerator(seed: 7)
        var worstHSL = 0.0, worstHSV = 0.0
        for _ in 0..<Self.samples {
            let rgb = rng.rgb()
            worstHSL = max(worstHSL, ColorSpaces.hslToRGB(ColorSpaces.rgbToHSL(rgb)).maxDifference(rgb))
            worstHSV = max(worstHSV, ColorSpaces.hsvToRGB(ColorSpaces.rgbToHSV(rgb)).maxDifference(rgb))
            let hsl = ColorSpaces.rgbToHSL(rgb), hsv = ColorSpaces.rgbToHSV(rgb)
            #expect((0..<360).contains(hsl.h) && (0...1).contains(hsl.s) && (0...1).contains(hsl.l))
            #expect((0..<360).contains(hsv.h) && (0...1).contains(hsv.s) && (0...1).contains(hsv.v))
        }
        #expect(worstHSL < 1e-9, "HSL worst \(worstHSL)")
        #expect(worstHSV < 1e-9, "HSV worst \(worstHSV)")
        // HSL → RGB → HSL for well-conditioned inputs (s and l away from the degenerate edges).
        for _ in 0..<Self.samples {
            let hsl = HSL(h: rng.uniform(0...359.9), s: rng.uniform(0.05...1), l: rng.uniform(0.05...0.95))
            let back = ColorSpaces.rgbToHSL(ColorSpaces.hslToRGB(hsl))
            #expect(ColorMath.hueDistance(back.h, hsl.h) < 1e-6)
            #expect(abs(back.s - hsl.s) < 1e-9 && abs(back.l - hsl.l) < 1e-9)
        }
    }

    @Test("Hex is an exact 8-bit round trip")
    func hexRoundTrip() {
        // Every channel level exercised on every channel…
        for level in 0...255 {
            for (r, g, b) in [(level, 0, 0), (0, level, 0), (0, 0, level), (level, level, level), (level, 255 - level, level / 2)] {
                let expected = String(format: "#%02X%02X%02X", r, g, b)
                let color = ColorValue(r8: r, g8: g, b8: b)
                #expect(color.hex == expected)
                #expect(ColorValue(hex: expected)?.hex == expected)
            }
        }
        // …plus random triples with alpha.
        var rng = SeededGenerator(seed: 8)
        for _ in 0..<Self.samples {
            let r = rng.int(below: 256), g = rng.int(below: 256), b = rng.int(below: 256), a = rng.int(below: 256)
            let rgbHex = String(format: "#%02X%02X%02X", r, g, b)
            let rgbaHex = String(format: "#%02X%02X%02X%02X", r, g, b, a)
            #expect(ColorValue(r8: r, g8: g, b8: b).hex == rgbHex)
            let parsed = ColorValue(hex: rgbaHex)
            #expect(parsed?.hex == rgbHex)
            #expect(parsed.map { ColorSpaces.hexString($0.srgbMappedRGB, alpha: $0.alpha) } == rgbaHex)
        }
    }

    @Test("CIE Lab (D50) round trip")
    func cieLabRoundTrip() {
        var rng = SeededGenerator(seed: 9)
        var worst = 0.0
        for _ in 0..<Self.samples {
            let color = rng.srgbColor()
            let back = ColorSpaces.color(fromCIELab: ColorSpaces.cieLab(from: color))
            worst = max(worst, back.distance(to: color))
        }
        #expect(worst < 1e-9, "worst ΔEOK \(worst)")
        // Lab → color → Lab across the Lab cube (including the linear segment near black).
        for _ in 0..<Self.samples {
            let lab = CIELab(l: rng.uniform(0...100), a: rng.uniform(-80...80), b: rng.uniform(-80...80))
            let back = ColorSpaces.cieLab(from: ColorSpaces.color(fromCIELab: lab))
            #expect(abs(back.l - lab.l) < 1e-6 && abs(back.a - lab.a) < 1e-6 && abs(back.b - lab.b) < 1e-6)
        }
    }

    @Test("OKLab ↔ OKLCH round trip")
    func oklchRoundTrip() {
        var rng = SeededGenerator(seed: 10)
        for _ in 0..<Self.samples {
            let lab = OKLab(l: rng.unit(), a: rng.uniform(-0.4...0.4), b: rng.uniform(-0.4...0.4))
            let back = lab.lch.lab
            #expect(lab.distance(to: back) < 1e-12)
        }
    }

    @Test("No NaN or infinity for any representation, including wild inputs")
    func noNonFiniteValues() {
        var rng = SeededGenerator(seed: 11)
        var colors: [ColorValue] = []
        for _ in 0..<Self.samples {
            colors.append(rng.wideOKLCH(l: 0...1, maxChroma: 0.5))
            colors.append(ColorValue(rgb: RGB(r: rng.uniform(-0.5...1.5), g: rng.uniform(-0.5...1.5), b: rng.uniform(-0.5...1.5))))
        }
        colors += [
            .white, .black, oklch(0, 0, 0), oklch(1, 0, 0), oklch(0, 0.3, 120), oklch(1, 0.3, 300),
            oklch(0.5, 0, 0), oklch(0.0001, 0.0001, 10), oklch(0.9999, 0.4, 200),
            ColorValue(xyz: XYZ(x: 0, y: 0, z: 0)), ColorValue(rgb: RGB(r: 1, g: 1, b: 1), space: .displayP3),
        ]
        for color in colors {
            #expect(color.allRepresentationsFinite, "\(color.lab)")
            #expect(color.hex.count == 7)
            #expect(color.srgbMappedRGB.isInUnitCube(epsilon: 0))
            #expect(color.displayP3MappedRGB.isInUnitCube(epsilon: 0))
        }
    }
}
