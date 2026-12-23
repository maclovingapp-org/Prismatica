import Foundation
import Testing
import ColorEngine
@testable import PrismaticaCore

@Suite("20-color palettes through every format")
struct LargePaletteFormatTests {
    static let twenty: PaletteDocument = {
        let colors = try? PaletteGenerator().generate(GenerationRequest(size: 20, seed: 20)).colors
        return PaletteDocument(name: "Twenty", colors: colors ?? [])
    }()

    @Test("Every export format succeeds for 20 colors", arguments: ExportFormat.allCases)
    func exports(format: ExportFormat) throws {
        #expect(Self.twenty.swatches.count == 20)
        let artifact = try PaletteExporter.export(Self.twenty, format: format, options: ExportOptions())
        #expect(!artifact.data.isEmpty)
    }

    @Test("Swatch-file and link round trips keep all 20 colors in order",
          arguments: [ExportFormat.gpl, .ase, .jsonTokens, .shareURL, .cssVariables, .hexList])
    func roundTrip(format: ExportFormat) throws {
        let artifact = try PaletteExporter.export(Self.twenty, format: format, options: ExportOptions())
        let imported = try PaletteImporter.importPalettes(from: artifact.data, filename: "twenty.\(artifact.fileExtension)")
        #expect(imported.count == 1)
        #expect(imported.first?.colors.map(\.hex) == Self.twenty.colors.map(\.hex))
    }
}
