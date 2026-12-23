import Foundation
import Testing
import ColorEngine
@testable import PrismaticaCore

enum Fixture {
    static func url(_ name: String, _ ext: String) throws -> URL {
        try #require(Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures/formats"),
                     "Missing fixture \(name).\(ext)")
    }

    static func data(_ name: String, _ ext: String) throws -> Data {
        try Data(contentsOf: url(name, ext))
    }

    static func importFile(_ name: String, _ ext: String) throws -> [PaletteDocument] {
        try PaletteImporter.importPalettes(from: data(name, ext), filename: "\(name).\(ext)")
    }
}

enum TestPalettes {
    static func hex(_ s: String) -> ColorValue {
        ColorValue(hex: s) ?? .black
    }

    /// Five sRGB colors with a mix of custom names and roles.
    static let coastal = PaletteDocument(name: "Coastal Dusk", swatches: [
        Swatch(color: hex("264653"), customName: "Deep Sea"),
        Swatch(color: hex("2A9D8F"), role: .primary),
        Swatch(color: hex("E9C46A"), customName: "Saffron", role: .accent),
        Swatch(color: hex("F4A261"), customName: "Sandy Brown"),
        Swatch(color: hex("E76F51"), customName: "Burnt Sienna"),
    ])

    /// A Display P3 red outside sRGB, a translucent color and a plain one.
    static let wide = PaletteDocument(name: "Neon & <Glass>", swatches: [
        Swatch(color: ColorValue(rgb: RGB(r: 1, g: 0.1, b: 0.05), space: .displayP3), customName: "P3 Red"),
        Swatch(color: hex("26465380"), customName: "Glass"),
        Swatch(color: hex("2A9D8F"), customName: "Teal \"Quoted\""),
    ])

    /// Awkward names for identifier and token generation.
    static let awkward = PaletteDocument(name: "Naming Edge Cases", swatches: [
        Swatch(color: hex("264653"), customName: "Deep Sea"),
        Swatch(color: hex("12344A"), customName: "Deep Sea"),
        Swatch(color: hex("E76F51"), customName: "3D Orange"),
        Swatch(color: hex("FF0000"), customName: "Red"),
        Swatch(color: hex("F4A261"), customName: "Crème Brûlée!"),
        Swatch(color: hex("2A9D8F"), role: .mutedText),
        Swatch(color: hex("111111"), customName: "default"),
    ])

    static func options(_ configure: (inout ExportOptions) -> Void = { _ in }) -> ExportOptions {
        var options = ExportOptions()
        configure(&options)
        return options
    }

    static func text(_ palette: PaletteDocument, _ format: ExportFormat,
                     _ configure: (inout ExportOptions) -> Void = { _ in }) throws -> String {
        let artifact = try PaletteExporter.export(palette, format: format, options: options(configure))
        return try #require(artifact.text)
    }
}

/// Collects element names from an XML document.
final class XMLCollector: NSObject, XMLParserDelegate {
    var elements: [String] = []
    var text = ""

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        elements.append(elementName)
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }
}

extension String {
    /// All regex capture-group-1 matches.
    func captures(_ pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: self, range: NSRange(startIndex..., in: self)).compactMap {
            Range($0.range(at: 1), in: self).map { String(self[$0]) }
        }
    }
}
