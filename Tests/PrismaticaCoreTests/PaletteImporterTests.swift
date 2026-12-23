import Foundation
import Testing
import ColorEngine
@testable import PrismaticaCore

@Suite("Palette import")
struct PaletteImporterTests {
    // MARK: - Fixtures

    @Test func gimpPalette() throws {
        let palettes = try Fixture.importFile("sample", "gpl")
        let palette = try #require(palettes.first)
        #expect(palettes.count == 1)
        #expect(palette.name == "Coastal Dusk")
        #expect(palette.source == .imported(format: "GPL"))
        #expect(palette.colors.map(\.hex) == ["#264653", "#2A9D8F", "#E9C46A", "#F4A261", "#E76F51"])
        #expect(palette.swatches.map(\.customName) == ["Deep Sea", "Persian Green", "Saffron", "Sandy Brown", "Burnt Sienna"])
    }

    @Test func cssCustomProperties() throws {
        let palette = try #require(try Fixture.importFile("sample", "css").first)
        #expect(palette.name == "sample")
        #expect(palette.source == .imported(format: "CSS"))
        // --brand-spacing, --brand-z-index and var() references are not colors.
        #expect(palette.swatches.count == 5)
        #expect(palette.swatches.map(\.customName) == ["Primary", "Secondary", "Saffron", "Sandy Brown", "Vivid Red"])
        #expect(palette.swatches.map(\.role) == [.primary, .secondary, .accent, nil, nil])
        #expect(palette.colors[0].hex == "#264653")
        #expect(palette.colors[1].hex == "#2A9D8F")
        #expect(palette.colors[2] == (try ColorParser.parse("hsl(43, 74%, 66%)")))
        #expect(palette.colors[3] == (try ColorParser.parse("oklch(77.7% 0.121 58.6)")))
        #expect(!palette.colors[4].isInGamut(.sRGB))
        #expect(palette.colors[4].authoredSpace == .displayP3)
    }

    @Test func prismaticaJSON() throws {
        let palette = try #require(try Fixture.importFile("sample", "json").first)
        #expect(palette.name == "Harbor Lights")
        #expect(palette.source == .imported(format: "JSON"))
        #expect(palette.swatches.map(\.customName) == ["Fog", "Signal Red", "Glass"])
        #expect(palette.swatches.map(\.role) == [.background, .primary, nil])
        #expect(palette.colors[0].hex == "#F4F1EA")
        let p3 = palette.colors[1].displayP3
        #expect(abs(p3.r - 0.95) < 1e-6 && abs(p3.g - 0.2) < 1e-6 && abs(p3.b - 0.1) < 1e-6)
        #expect(!palette.colors[1].isInGamut(.sRGB))
        #expect(palette.colors[2].hexWithAlpha == "#26465380")
        #expect(abs(palette.colors[2].alpha - 128.0 / 255) < 1e-9)
    }

    @Test func w3cDesignTokens() throws {
        let palette = try #require(try Fixture.importFile("tokens", "json").first)
        #expect(palette.source == .imported(format: "Design Tokens"))
        #expect(palette.name == "tokens")
        #expect(palette.swatches.map(\.customName) == ["Base Blue", "Base Sand", "Brand Primary", "Brand Surface", "Status Danger"])
        #expect(palette.colors.map(\.hex) == ["#1D4ED8", "#E9C46A", "#1D4ED8", "#FFFFFF", "#E76F51"])
    }

    @Test func textList() throws {
        let palette = try #require(try Fixture.importFile("list", "txt").first)
        #expect(palette.source == .imported(format: "Text"))
        #expect(palette.colors.map(\.hex) == ["#264653", "#2A9D8F", "#E9C46A", "#F4A261",
                                              (try ColorParser.parse("hsl(12, 76%, 61%)")).hex, "#F4A261"])
        #expect(palette.swatches.map(\.customName) == ["Deep Sea", "Persian Green", "Saffron", "Sandy Brown", nil, nil])
    }

    @Test func coolorsURLFile() throws {
        let palette = try #require(try Fixture.importFile("coolors-url", "txt").first)
        #expect(palette.source == .imported(format: "Coolors"))
        #expect(palette.colors.map(\.hex) == ["#264653", "#2A9D8F", "#E9C46A", "#F4A261", "#E76F51"])
    }

    @Test func adobeSwatchExchangeFromIndependentWriter() throws {
        let palettes = try Fixture.importFile("sample", "ase")
        #expect(palettes.map(\.name) == ["sample", "Coastal Dusk", "Accent"])
        #expect(palettes.allSatisfy { $0.source == .imported(format: "ASE") })
        #expect(palettes[0].swatches.map(\.customName) == ["Loose Leaf"])
        #expect(palettes[0].colors.map(\.hex) == ["#2A9D8F"])

        let group = palettes[1]
        #expect(group.swatches.map(\.customName) == ["Deep Sea", "Mid Gray", "Lab Rose", "Print Orange"])
        #expect(group.colors[0].hex == "#264653")
        #expect(group.colors[1].hex == "#808080")
        // LAB is stored with L in 0…1 and a/b in real units (D50).
        let lab = ColorSpaces.color(fromCIELab: CIELab(l: 50, a: 20, b: -30))
        #expect(group.colors[2].hex == lab.hex)
        let roundTrip = ColorSpaces.cieLab(from: group.colors[2])
        #expect(abs(roundTrip.l - 50) < 0.01 && abs(roundTrip.a - 20) < 0.01 && abs(roundTrip.b + 30) < 0.01)
        #expect(group.colors[3].hex == "#FF8000")
        #expect(palettes[2].colors.map(\.hex) == ["#E9C46A"])
    }

    // MARK: - Strings

    @Test func coolorsStringsAndLinks() throws {
        for input in ["https://coolors.co/264653-2a9d8f-e9c46a", "https://coolors.co/palette/264653-2a9d8f-e9c46a",
                      "264653-2a9d8f-e9c46a", "  264653-2A9D8F-e9c46a\n"] {
            let palette = try #require(try PaletteImporter.importText(input).first)
            #expect(palette.colors.map(\.hex) == ["#264653", "#2A9D8F", "#E9C46A"], "\(input)")
            #expect(palette.name == PaletteImporter.defaultName)
        }
    }

    @Test func prismaticaLink() throws {
        let palette = try #require(try PaletteImporter.importText("prismatica://palette/264653-2a9d8f80?name=Coastal%20Dusk").first)
        #expect(palette.name == "Coastal Dusk")
        #expect(palette.source == .imported(format: "Prismatica Link"))
        #expect(palette.colors.map(\.hexWithAlpha) == ["#264653", "#2A9D8F80"])
    }

    @Test func suggestedNameIsUsedWhenTheInputHasNone() throws {
        let palette = try #require(try PaletteImporter.importText("#264653 #2a9d8f", suggestedName: "Clipboard").first)
        #expect(palette.name == "Clipboard")
        #expect(palette.colors.count == 2)
    }

    @Test func genericJSONShapes() throws {
        let array = try #require(try PaletteImporter.importText(##"["#264653", "2a9d8f", "rgb(233, 196, 106)", "not a color"]"##).first)
        #expect(array.colors.map(\.hex) == ["#264653", "#2A9D8F", "#E9C46A"])
        #expect(array.swatches.allSatisfy { $0.customName == nil })

        // Object key order is the palette order, not alphabetical.
        let object = try #require(try PaletteImporter.importText(##"{"zeta": "#264653", "alpha": "#2a9d8f", "mid": "#e9c46a"}"##).first)
        #expect(object.swatches.map(\.customName) == ["Zeta", "Alpha", "Mid"])
        #expect(object.colors.map(\.hex) == ["#264653", "#2A9D8F", "#E9C46A"])

        let named = try #require(try PaletteImporter.importText(
            ##"{"name": "Objects", "colors": [{"name": "Deep Sea", "hex": "#264653"}, {"name": "Teal", "color": "#2a9d8f"}]}"##).first)
        #expect(named.name == "Objects")
        #expect(named.swatches.map(\.customName) == ["Deep Sea", "Teal"])
    }

    @Test func largePalettesAreSplitIntoChunks() throws {
        let hexes = (0..<50).map { String(format: "#%02X%02X%02X", $0 * 5, 255 - $0 * 5, 128) }
        let palettes = try PaletteImporter.importText(hexes.joined(separator: "\n"), suggestedName: "Big")
        #expect(palettes.map(\.name) == ["Big (1 of 3)", "Big (2 of 3)", "Big (3 of 3)"])
        #expect(palettes.map(\.swatches.count) == [20, 20, 10])
        #expect(palettes.flatMap(\.colors).map(\.hex) == hexes)
    }

    @Test func latin1TextIsDecoded() throws {
        let text = "GIMP Palette\nName: Cr\u{E8}me\n38 70 83\tCr\u{E8}me Br\u{FB}l\u{E9}e\n"
        let data = try #require(text.data(using: .isoLatin1))
        let palette = try #require(try PaletteImporter.importPalettes(from: data, filename: "latin.gpl").first)
        #expect(palette.name == "Crème")
        #expect(palette.swatches.first?.customName == "Crème Brûlée")
    }

    @Test func gimpRGBAChannels() throws {
        let text = "GIMP Palette\nName: Alpha\nChannels: RGBA\n38 70 83 128 Glass\n"
        let palette = try #require(try PaletteImporter.importText(text).first)
        #expect(palette.colors.first?.hexWithAlpha == "#26465380")
        #expect(palette.swatches.first?.customName == "Glass")
    }

    // MARK: - Errors

    @Test func malformedGPLLineReportsLineNumber() throws {
        let data = try Fixture.data("bad", "gpl")
        let expected = ImportError.invalidGPL(line: 7, reason: "has 2 numbers; expected R G B.")
        #expect(throws: expected) { try PaletteImporter.importPalettes(from: data, filename: "bad.gpl") }
        #expect(expected.errorDescription == "Line 7 of the GIMP palette has 2 numbers; expected R G B.")
        #expect(expected.recoverySuggestion != nil)
    }

    @Test func gplValueOutOfRange() {
        #expect(throws: ImportError.invalidGPL(line: 3, reason: "has the value 300; values must be between 0 and 255.")) {
            try PaletteImporter.importText("GIMP Palette\nName: X\n300 0 0 Too Red\n")
        }
    }

    @Test func gplWithoutHeader() {
        #expect(throws: ImportError.invalidGPL(line: 1, reason: "doesn’t start with “GIMP Palette”.")) {
            try PaletteImporter.importPalettes(from: Data("38 70 83 Deep Sea\n".utf8), filename: "colors.gpl")
        }
    }

    @Test func gplWithoutColors() {
        #expect(throws: ImportError.noColorsFound) {
            try PaletteImporter.importText("GIMP Palette\nName: Empty\n#\n")
        }
    }

    @Test func truncatedASE() throws {
        let data = try Fixture.data("truncated", "ase")
        #expect(throws: ImportError.invalidASE("The file ends unexpectedly in block 4 of 10.")) {
            try PaletteImporter.importPalettes(from: data, filename: "truncated.ase")
        }
    }

    @Test func unsupportedASEColorModel() throws {
        let data = try Fixture.data("unsupported-model", "ase")
        #expect(throws: ImportError.unsupportedASEColorModel("HSB")) {
            try PaletteImporter.importPalettes(from: data, filename: "unsupported-model.ase")
        }
    }

    @Test func aseWithoutSignature() {
        #expect(throws: ImportError.invalidASE("It doesn’t start with the “ASEF” signature.")) {
            try PaletteImporter.importPalettes(from: Data("hello".utf8), filename: "swatches.ase")
        }
    }

    @Test func aseHeaderOnly() {
        #expect(throws: ImportError.invalidASE("The file header is incomplete.")) {
            try PaletteImporter.importPalettes(from: Data("ASEF".utf8) + Data([0, 1]), filename: nil)
        }
    }

    @Test func aseUnsupportedVersion() {
        #expect(throws: ImportError.invalidASE("Version 2 isn’t supported; only version 1 is.")) {
            try PaletteImporter.importPalettes(from: Data("ASEF".utf8) + Data([0, 2, 0, 0, 0, 0, 0, 0]), filename: nil)
        }
    }

    @Test func aseWithNoColors() {
        #expect(throws: ImportError.noColorsFound) {
            try PaletteImporter.importPalettes(from: Data("ASEF".utf8) + Data([0, 1, 0, 0, 0, 0, 0, 0]), filename: "empty.ase")
        }
    }

    @Test func invalidJSONReportsPosition() throws {
        let data = try Fixture.data("bad", "json")
        #expect(throws: ImportError.invalidJSON("Unexpected character “}” at line 4, column 1.")) {
            try PaletteImporter.importPalettes(from: data, filename: "bad.json")
        }
    }

    @Test func prismaticaJSONWithBrokenColor() {
        let json = ##"{"name": "X", "generator": "Prismatica", "colors": [{"hex": "#264653"}, {"name": "Nope"}]}"##
        #expect(throws: ImportError.invalidJSON("Color 2 has no valid “hex” value.")) {
            try PaletteImporter.importText(json)
        }
    }

    @Test func jsonWithoutColors() {
        #expect(throws: ImportError.noColorsFound) {
            try PaletteImporter.importText(#"{"spacing": {"small": {"$value": "4px"}}}"#)
        }
    }

    @Test func emptyInput() {
        #expect(throws: ImportError.empty) { try PaletteImporter.importPalettes(from: Data(), filename: "x.txt") }
        #expect(throws: ImportError.empty) { try PaletteImporter.importText("  \n\t ") }
    }

    @Test func textWithoutColors() {
        #expect(throws: ImportError.noColorsFound) { try PaletteImporter.importText("Just some words, 100 of them.") }
        #expect(throws: ImportError.noColorsFound) { try PaletteImporter.importText(":root { --gap: 4px; --z: 100; }") }
    }

    @Test func invalidPrismaticaLink() {
        #expect(throws: ImportError.invalidLink("“xyz” isn’t a 6- or 8-digit hex color.")) {
            try PaletteImporter.importText("prismatica://palette/264653-xyz")
        }
        #expect(throws: ImportError.invalidLink("It doesn’t contain any colors.")) {
            try PaletteImporter.importText("prismatica://palette/")
        }
    }

    @Test func unsupportedFileTypes() {
        #expect(throws: ImportError.unsupportedFileType("PNG")) {
            try PaletteImporter.importPalettes(from: Data([0x89, 0x50, 0x4E, 0x47]), filename: "photo.png")
        }
        let binary = Data([0x00, 0xFF, 0xFE, 0x00, 0xC3, 0x28])
        #expect(throws: ImportError.unreadable("It doesn’t contain text Prismatica understands.")) {
            try PaletteImporter.importPalettes(from: binary, filename: "mystery.bin")
        }
    }

    @Test func errorsHaveFriendlyText() {
        let errors: [ImportError] = [
            .empty, .noColorsFound, .invalidJSON("x"), .invalidGPL(line: 1, reason: "x"), .invalidASE("x"),
            .unsupportedASEColorModel("x"), .invalidLink("x"), .unsupportedFileType("x"), .unreadable("x"),
        ]
        for error in errors {
            #expect(error.errorDescription?.isEmpty == false)
            #expect(error.recoverySuggestion?.isEmpty == false)
        }
    }
}
