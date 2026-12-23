import Foundation
import Testing
import ColorEngine
@testable import PrismaticaCore

/// Export → import must preserve order, exact 8-bit hex values, and the names
/// and roles each format can carry.
@Suite("Format round trips")
struct FormatRoundTripTests {
    let coastal = TestPalettes.coastal

    private func roundTrip(_ palette: PaletteDocument, _ format: ExportFormat,
                           _ configure: (inout ExportOptions) -> Void = { _ in }) throws -> PaletteDocument {
        let artifact = try PaletteExporter.export(palette, format: format, options: TestPalettes.options(configure))
        let palettes = try PaletteImporter.importPalettes(from: artifact.data, filename: artifact.suggestedFilename)
        #expect(palettes.count == 1)
        return try #require(palettes.first)
    }

    @Test func gpl() throws {
        let imported = try roundTrip(coastal, .gpl)
        #expect(imported.name == coastal.name)
        #expect(imported.colors.map(\.hex) == coastal.colors.map(\.hex))
        #expect(imported.swatches.map(\.displayName) == coastal.swatches.map(\.displayName))
    }

    @Test func ase() throws {
        let imported = try roundTrip(coastal, .ase)
        #expect(imported.name == coastal.name)
        #expect(imported.colors.map(\.hex) == coastal.colors.map(\.hex))
        #expect(imported.swatches.map(\.displayName) == coastal.swatches.map(\.displayName))
    }

    @Test func jsonSRGB() throws {
        for palette in [coastal, TestPalettes.wide, TestPalettes.awkward] {
            let imported = try roundTrip(palette, .jsonTokens) { $0.includeAccessibility = true }
            #expect(imported.name == palette.name)
            #expect(imported.colors.map(\.hexWithAlpha) == palette.colors.map(\.hexWithAlpha))
            #expect(imported.swatches.map(\.displayName) == palette.swatches.map(\.displayName))
            #expect(imported.swatches.map(\.role) == palette.swatches.map(\.role))
        }
    }

    @Test func jsonDisplayP3KeepsWideGamut() throws {
        let palette = TestPalettes.wide
        let imported = try roundTrip(palette, .jsonTokens) { $0.colorSpace = .displayP3 }
        #expect(imported.colors.map(\.hexWithAlpha) == palette.colors.map(\.hexWithAlpha))
        #expect(!imported.colors[0].isInGamut(.sRGB))
        #expect(imported.colors[0].distance(to: palette.colors[0]) < 0.001)
        #expect(imported.colors[1].alpha == palette.colors[1].alpha)
    }

    @Test func shareURL() throws {
        for palette in [coastal, TestPalettes.wide] {
            let url = try TestPalettes.text(palette, .shareURL)
            let imported = try #require(try PaletteImporter.importText(url).first)
            #expect(imported.name == palette.name)
            #expect(imported.colors.map(\.hexWithAlpha) == palette.colors.map(\.hexWithAlpha))
        }
    }

    @Test func cssVariables() throws {
        let imported = try roundTrip(coastal, .cssVariables)
        #expect(imported.name == coastal.name)
        #expect(imported.colors.map(\.hex) == coastal.colors.map(\.hex))
        #expect(imported.swatches.map(\.displayName) == coastal.swatches.map(\.displayName))
        #expect(imported.swatches.map(\.role) == coastal.swatches.map(\.role))
    }

    @Test func cssVariablesDisplayP3() throws {
        let palette = TestPalettes.wide
        let imported = try roundTrip(palette, .cssVariables) { $0.colorSpace = .displayP3 }
        #expect(imported.colors.count == 3)
        // The P3 redeclaration wins only where it adds gamut; sRGB colors keep exact hex.
        #expect(!imported.colors[0].isInGamut(.sRGB))
        #expect(imported.colors[0].distance(to: palette.colors[0]) < 0.001)
        #expect(Array(imported.colors.dropFirst()).map(\.hexWithAlpha) == Array(palette.colors.dropFirst()).map(\.hexWithAlpha))
    }

    @Test func cssOKLCHKeepsExactFallbacks() throws {
        let imported = try roundTrip(coastal, .cssOKLCH)
        #expect(imported.colors.map(\.hex) == coastal.colors.map(\.hex))
        #expect(imported.swatches.map(\.role) == coastal.swatches.map(\.role))
    }

    @Test func textLists() throws {
        for format in [ExportFormat.hexList, .rgbList] {
            let imported = try roundTrip(coastal, format)
            #expect(imported.name == coastal.name, "\(format)")
            #expect(imported.colors.map(\.hex) == coastal.colors.map(\.hex), "\(format)")
            #expect(imported.swatches.map(\.displayName) == coastal.swatches.map(\.displayName), "\(format)")
        }
        // HSL and OKLCH text are rounded, so compare perceptually.
        for format in [ExportFormat.hslList, .oklchList] {
            let imported = try roundTrip(coastal, format)
            #expect(imported.swatches.map(\.displayName) == coastal.swatches.map(\.displayName), "\(format)")
            for (a, b) in zip(imported.colors, coastal.colors) {
                #expect(a.distance(to: b) < 0.01, "\(format)")
            }
        }
    }

    @Test func tailwindImportsThemeBlock() throws {
        let imported = try roundTrip(coastal, .tailwind)
        #expect(imported.colors.count == 5)
        for (a, b) in zip(imported.colors, coastal.colors) { #expect(a.distance(to: b) < 0.005) }
        #expect(imported.swatches.map(\.role) == coastal.swatches.map(\.role))
    }
}
