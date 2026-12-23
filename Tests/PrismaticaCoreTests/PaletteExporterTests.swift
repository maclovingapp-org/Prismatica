import CoreGraphics
import Foundation
import ImageIO
import Testing
import ColorEngine
@testable import PrismaticaCore

@Suite("Palette export")
struct PaletteExporterTests {
    let coastal = TestPalettes.coastal

    // MARK: - Metadata

    @Test func everyFormatExportsWithConsistentMetadata() throws {
        let options = TestPalettes.options { $0.width = 400; $0.height = 240; $0.imageScale = 1 }
        for format in ExportFormat.allCases {
            let artifact = try PaletteExporter.export(coastal, format: format, options: options)
            #expect(!artifact.data.isEmpty, "\(format)")
            #expect((artifact.text != nil) == format.isText, "\(format)")
            #expect(artifact.fileExtension == format.fileExtension)
            #expect(artifact.utTypeIdentifier == format.utTypeIdentifier)
            #expect(artifact.suggestedFilename.hasPrefix("coastal-dusk"))
            #expect(artifact.suggestedFilename.hasSuffix(".\(format.fileExtension)"))
            #expect(!format.displayName.isEmpty && !format.symbolName.isEmpty)
            #expect(format.category.formats.contains(format))
        }
        #expect(ExportFormat.cssVariables.displayName == "CSS Variables")
        #expect(ExportFormat.ase.utTypeIdentifier == "com.adobe.ase")
        #expect(ExportFormat.png.isImage && !ExportFormat.png.isText)
        #expect(ExportFormat.svg.isImage && ExportFormat.svg.isText)
    }

    @Test func emptyPaletteIsRejected() {
        let empty = PaletteDocument(name: "Empty", swatches: [])
        #expect(throws: ExportError.emptyPalette) {
            try PaletteExporter.export(empty, format: .hexList, options: ExportOptions())
        }
    }

    @Test func invalidSheetSizeIsRejected() {
        let options = TestPalettes.options { $0.width = 0 }
        #expect(throws: ExportError.invalidSize(width: 0, height: 900)) {
            try PaletteExporter.export(coastal, format: .png, options: options)
        }
    }

    // MARK: - Headers and color space statements

    @Test func textExportsStateNameAndColorSpace() throws {
        for format in ExportFormat.allCases where format.isText && format != .shareURL {
            let srgb = try TestPalettes.text(coastal, format)
            #expect(srgb.contains("Coastal Dusk"), "\(format)")
            #expect(srgb.contains("Values: sRGB") || srgb.contains("values: sRGB"), "\(format)")

            let p3 = try TestPalettes.text(coastal, format) { $0.colorSpace = .displayP3 }
            if format.supportsDisplayP3 {
                #expect(p3.contains("Display P3"), "\(format)")
            } else {
                #expect(p3.contains("can’t store Display P3"), "\(format)")
                #expect(!p3.contains("display-p3"), "\(format)")
            }
        }
    }

    @Test func listsStartWithCommentHeader() throws {
        let text = try TestPalettes.text(coastal, .hexList)
        let lines = text.split(separator: "\n").map(String.init)
        #expect(lines[0] == "# Prismatica palette: Coastal Dusk (5 colors)")
        #expect(lines[1] == "# Values: sRGB")
        #expect(lines[2] == "Deep Sea: #264653")
        #expect(lines.count == 7)
        let bare = try TestPalettes.text(coastal, .hexList) { $0.includeNames = false }
        #expect(bare.contains("\n#2A9D8F\n"))
    }

    @Test func valueListsUseColorFormatter() throws {
        #expect(try TestPalettes.text(coastal, .rgbList).contains("Deep Sea: rgb(38, 70, 83)"))
        #expect(try TestPalettes.text(coastal, .hslList).contains("Deep Sea: \(ColorFormatter.string(coastal.colors[0], format: .hsl))"))
        #expect(try TestPalettes.text(coastal, .oklchList).contains("Deep Sea: \(ColorFormatter.oklchCSS(coastal.colors[0]))"))
    }

    // MARK: - Tokens

    @Test func cssVariablesUseRoleTokensAndPrefix() throws {
        let css = try TestPalettes.text(coastal, .cssVariables)
        #expect(css.hasPrefix("/* Prismatica palette: Coastal Dusk"))
        #expect(css.contains("--color-deep-sea: #264653;"))
        #expect(css.contains("--color-primary: #2A9D8F;"))
        #expect(css.contains("--color-accent: #E9C46A; /* Saffron */"))
        #expect(!css.contains("@supports"))
        let custom = try TestPalettes.text(coastal, .cssVariables) { $0.tokenPrefix = "Brand" }
        #expect(custom.contains("--brand-primary: #2A9D8F;"))
    }

    @Test func tokenNamesAreDeduplicatedAndSlugified() throws {
        let css = try TestPalettes.text(TestPalettes.awkward, .cssVariables)
        let tokens = css.captures(#"--([a-z0-9-]+):"#)
        #expect(tokens == ["color-deep-sea", "color-deep-sea-2", "color-3d-orange", "color-red",
                           "color-creme-brulee", "color-text-muted", "color-default"])
    }

    @Test func swiftIdentifiersAreValidAndUnique() throws {
        let code = try TestPalettes.text(TestPalettes.awkward, .swiftCode)
        #expect(code.contains("import SwiftUI") && code.contains("import AppKit"))
        #expect(code.contains("extension Color {") && code.contains("extension NSColor {"))
        let identifiers = code.captures(#"static let ([A-Za-z0-9_]+) = Color"#)
        #expect(identifiers == ["deepSea", "deepSea2", "color3dOrange", "redColor", "cremeBrulee", "textMuted", "defaultColor"])
        #expect(Set(identifiers).count == identifiers.count)
        #expect(identifiers.allSatisfy { $0.range(of: #"^[a-z][A-Za-z0-9]*$"#, options: .regularExpression) != nil })
        #expect(code.captures(#"static var ([A-Za-z0-9_]+): NSColor"#) == identifiers)
        #expect(code.contains("Color(.sRGB, red: 0.1490, green: 0.2745, blue: 0.3255, opacity: 1)"))
        #expect(code.contains("NSColor(srgbRed: 0.1490, green: 0.2745, blue: 0.3255, alpha: 1)"))
    }

    @Test func swiftCodeUsesDisplayP3WhenRequested() throws {
        let code = try TestPalettes.text(TestPalettes.wide, .swiftCode) { $0.colorSpace = .displayP3 }
        #expect(code.contains("// Values: Display P3"))
        #expect(code.contains("Color(.displayP3, red:"))
        #expect(code.contains("NSColor(displayP3Red:"))
        #expect(!code.contains(".sRGB"))
    }

    @Test func cssClassesCoverBackgroundTextAndBorder() throws {
        let css = try TestPalettes.text(coastal, .cssClasses)
        #expect(css.contains(".bg-primary { background-color: #2A9D8F; }"))
        #expect(css.contains(".text-primary { color: #2A9D8F; }"))
        #expect(css.contains(".border-primary { border-color: #2A9D8F; }"))
        #expect(css.contains(".bg-deep-sea { background-color: #264653; }"))
    }

    @Test func cssOKLCHHasFallbackAndSupportsBlock() throws {
        let css = try TestPalettes.text(coastal, .cssOKLCH)
        let root = try #require(css.range(of: "--color-primary: #2A9D8F;"))
        let supports = try #require(css.range(of: "@supports (color: oklch(0% 0 0))"))
        #expect(root.lowerBound < supports.lowerBound)
        #expect(css.contains("--color-primary: \(ColorFormatter.oklchCSS(coastal.colors[1].mapped(to: .sRGB)));"))
    }

    @Test func tailwindConfigAndThemeAlternative() throws {
        let js = try TestPalettes.text(coastal, .tailwind)
        #expect(js.contains("module.exports = {"))
        #expect(js.contains("'primary': '#2A9D8F',"))
        #expect(js.contains("'deep-sea': '#264653', // Deep Sea"))
        #expect(js.contains("@theme {"))
        #expect(js.contains("--color-primary: oklch("))
        let branded = try TestPalettes.text(coastal, .tailwind) { $0.tokenPrefix = "brand" }
        #expect(branded.contains("'brand-primary': '#2A9D8F',"))
        #expect(branded.contains("--color-brand-primary: oklch("))
    }

    @Test func gplIsWellFormed() throws {
        let gpl = try TestPalettes.text(coastal, .gpl)
        let lines = gpl.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        #expect(Array(lines.prefix(3)) == ["GIMP Palette", "Name: Coastal Dusk", "Columns: 5"])
        #expect(lines.contains("#"))
        #expect(lines.contains(" 38  70  83\tDeep Sea"))
        #expect(lines.contains("233 196 106\tSaffron"))
    }

    @Test func aseHasSignatureAndBlockCount() throws {
        let data = try PaletteExporter.export(coastal, format: .ase, options: ExportOptions()).data
        #expect(data.prefix(4) == Data("ASEF".utf8))
        #expect(Array(data[4..<8]) == [0, 1, 0, 0])
        #expect(Array(data[8..<12]) == [0, 0, 0, 7])
        #expect(Array(data[12..<14]) == [0xC0, 0x01])
        #expect(Array(data.suffix(6)) == [0xC0, 0x02, 0, 0, 0, 0])
    }

    @Test func shareURLFormat() throws {
        let url = try TestPalettes.text(coastal, .shareURL)
        #expect(url == "prismatica://palette/264653-2a9d8f-e9c46a-f4a261-e76f51?name=Coastal%20Dusk")
        let wide = try TestPalettes.text(TestPalettes.wide, .shareURL)
        #expect(wide.contains("-26465380-"))
        #expect(wide.hasSuffix("?name=Neon%20%26%20%3CGlass%3E"))
    }

    // MARK: - JSON

    @Test func jsonParsesAndPreservesOrder() throws {
        let artifact = try PaletteExporter.export(coastal, format: .jsonTokens,
                                                  options: TestPalettes.options { $0.includeAccessibility = true })
        let object = try #require(try JSONSerialization.jsonObject(with: artifact.data) as? [String: Any])
        #expect(object["name"] as? String == "Coastal Dusk")
        #expect(object["colorSpace"] as? String == "srgb")
        #expect(object["generator"] as? String == "Prismatica")
        let colors = try #require(object["colors"] as? [[String: Any]])
        #expect(colors.map { $0["hex"] as? String } == coastal.colors.map(\.hex))
        #expect(colors.map { $0["token"] as? String } == ["color-deep-sea", "color-primary", "color-accent", "color-sandy-brown", "color-burnt-sienna"])
        #expect(colors[1]["role"] as? String == "primary")
        #expect(colors[0]["role"] is NSNull)
        #expect(colors[0]["$type"] as? String == "color")
        #expect(colors[0]["$value"] as? String == "#264653")
        #expect(colors[0]["gamut"] as? String == "srgb")
        let accessibility = try #require(object["accessibility"] as? [String: Any])
        let contrast = try #require(accessibility["contrast"] as? [[String: Any]])
        #expect(contrast.count == 5)
        let deepSeaVsWhite = try #require(contrast[0]["vsWhite"] as? Double)
        #expect(abs(deepSeaVsWhite - Contrast.ratio(coastal.colors[0], .white)) < 0.01)
        #expect((accessibility["colorVisionRobustness"] as? [String: Any])?["score"] is Double)
        // Key order in the text is stable and hand-built.
        let text = try #require(artifact.text)
        let nameKey = try #require(text.range(of: "\"name\""))
        let colorsKey = try #require(text.range(of: "\"colors\""))
        #expect(nameKey.lowerBound < colorsKey.lowerBound)
        #expect(text.contains("\n  \"colors\": [\n"))
    }

    @Test func jsonEscapesStrings() throws {
        let artifact = try PaletteExporter.export(TestPalettes.wide, format: .jsonTokens, options: ExportOptions())
        let object = try #require(try JSONSerialization.jsonObject(with: artifact.data) as? [String: Any])
        #expect(object["name"] as? String == "Neon & <Glass>")
        let colors = try #require(object["colors"] as? [[String: Any]])
        #expect(colors[2]["name"] as? String == "Teal \"Quoted\"")
    }

    @Test func srgbModeNeverEmitsOutOfRangeValues() throws {
        let json = try TestPalettes.text(TestPalettes.wide, .jsonTokens)
        let object = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let colors = try #require(object["colors"] as? [[String: Any]])
        for color in colors {
            for key in ["srgb", "displayP3"] {
                let channels = try #require(color[key] as? [Double])
                #expect(channels.allSatisfy { (0...1).contains($0) }, "\(key)")
            }
        }
        #expect(colors[0]["gamut"] as? String == "display-p3")
        #expect(!json.contains("display-p3 "))

        let swift = try TestPalettes.text(TestPalettes.wide, .swiftCode)
        let numbers = swift.captures(#"(?i)(?:red|green|blue|opacity|alpha): (-?[0-9.]+)"#).compactMap(Double.init)
        #expect(numbers.count == 24)
        #expect(numbers.allSatisfy { (0...1).contains($0) })
        #expect(swift.contains("Values: sRGB (wide-gamut colors are gamut-mapped to sRGB)"))
    }

    @Test func displayP3ModeEmitsP3Values() throws {
        let json = try TestPalettes.text(TestPalettes.wide, .jsonTokens) { $0.colorSpace = .displayP3 }
        let object = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        #expect(object["colorSpace"] as? String == "display-p3")
        let colors = try #require(object["colors"] as? [[String: Any]])
        #expect((colors[0]["$value"] as? String)?.hasPrefix("color(display-p3 ") == true)

        let css = try TestPalettes.text(TestPalettes.wide, .cssVariables) { $0.colorSpace = .displayP3 }
        #expect(css.contains("Values: Display P3 (sRGB fallbacks included)"))
        #expect(css.contains("@supports (color: color(display-p3 1 1 1)) {"))
        #expect(css.contains("--color-p3-red: color(display-p3 1.0000 0.1000 0.0500);"))
        #expect(css.contains("--color-glass: #26465380;"))
    }

    // MARK: - SVG

    @Test func svgIsValidXML() throws {
        for palette in [coastal, TestPalettes.wide, TestPalettes.awkward] {
            for orientation in ExportOrientation.allCases {
                let svg = try TestPalettes.text(palette, .svg) {
                    $0.orientation = orientation
                    $0.includeAccessibility = true
                    $0.colorSpace = .displayP3
                }
                let parser = XMLParser(data: Data(svg.utf8))
                let collector = XMLCollector()
                parser.delegate = collector
                #expect(parser.parse(), "\(parser.parserError.map(String.init(describing:)) ?? "")")
                #expect(collector.elements.first == "svg")
                #expect(collector.elements.filter { $0 == "rect" }.count == palette.swatches.count)
                #expect(collector.elements.contains("title"))
                #expect(collector.text.contains(palette.name))
            }
        }
    }

    @Test func svgLayoutAndP3Fill() throws {
        let svg = try TestPalettes.text(coastal, .svg) { $0.width = 1000; $0.height = 200 }
        #expect(svg.contains("width=\"1000\" height=\"200\" viewBox=\"0 0 1000 200\""))
        #expect(svg.contains("<rect x=\"200\" y=\"0\" width=\"200\" height=\"200\" fill=\"#2A9D8F\"/>"))
        #expect(!svg.contains("display-p3"))
        let vertical = try TestPalettes.text(coastal, .svg) { $0.width = 200; $0.height = 1000; $0.orientation = .vertical }
        #expect(vertical.contains("<rect x=\"0\" y=\"200\" width=\"200\" height=\"200\" fill=\"#2A9D8F\"/>"))
        let p3 = try TestPalettes.text(TestPalettes.wide, .svg) { $0.colorSpace = .displayP3 }
        #expect(p3.contains("fill=\"\(TestPalettes.wide.colors[0].hex)\" style=\"fill: color(display-p3 1.0000 0.1000 0.0500)\""))
        #expect(p3.contains("fill-opacity=\"0.502\""))
        #expect(p3.contains("<title id=\"palette-title\">Neon &amp; &lt;Glass&gt;</title>"))
    }

    // MARK: - PNG / PDF

    @Test func pngHasExpectedPixelSizeAndProfile() throws {
        for space in RGBSpace.allCases {
            let options = TestPalettes.options {
                $0.width = 800; $0.height = 450; $0.imageScale = 2; $0.colorSpace = space; $0.includeAccessibility = true
            }
            let data = try PaletteExporter.export(TestPalettes.wide, format: .png, options: options).data
            let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
            let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            #expect(image.width == 1600 && image.height == 900)
            let expected = space == .displayP3 ? CGColorSpace.displayP3 : CGColorSpace.sRGB
            #expect(image.colorSpace?.name == expected)
        }
    }

    @Test func pngDrawsSwatchesTopDownInTheirColors() throws {
        let palette = PaletteDocument(name: "Two", colors: [TestPalettes.hex("264653"), TestPalettes.hex("E9C46A")])
        let options = TestPalettes.options {
            $0.width = 400; $0.height = 800; $0.imageScale = 1; $0.orientation = .vertical
            $0.includeNames = false; $0.includeValues = false
        }
        let data = try PaletteExporter.export(palette, format: .png, options: options).data
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let pixels = try #require(image.dataProvider?.data as Data?)
        let bytesPerPixel = image.bitsPerPixel / 8
        func pixel(x: Int, y: Int) -> [UInt8] {
            let offset = y * image.bytesPerRow + x * bytesPerPixel
            return Array(pixels[offset..<offset + 3])
        }
        // Layout: title at top, first (top) block then second block.
        let top = pixel(x: 200, y: 300), bottom = pixel(x: 200, y: 600)
        #expect(zip(top, [0x26, 0x46, 0x53]).allSatisfy { abs(Int($0) - Int($1)) <= 1 }, "\(top)")
        #expect(zip(bottom, [0xE9, 0xC4, 0x6A]).allSatisfy { abs(Int($0) - Int($1)) <= 1 }, "\(bottom)")
        #expect(pixel(x: 2, y: 2).allSatisfy { $0 >= 0xF8 })
    }

    @Test func pdfHasOnePageOfRequestedSize() throws {
        let options = TestPalettes.options { $0.width = 842; $0.height = 595; $0.includeAccessibility = true; $0.colorSpace = .displayP3 }
        let data = try PaletteExporter.export(coastal, format: .pdf, options: options).data
        let provider = try #require(CGDataProvider(data: data as CFData))
        let document = try #require(CGPDFDocument(provider))
        #expect(document.numberOfPages == 1)
        let page = try #require(document.page(at: 1))
        #expect(page.getBoxRect(.mediaBox).size == CGSize(width: 842, height: 595))
    }

    @Test func renderingWorksOffTheMainThread() async throws {
        let palette = coastal
        let size = try await Task.detached(priority: .userInitiated) {
            try PaletteSheetRenderer.png(palette, options: TestPalettes.options { $0.width = 300; $0.height = 200 }).count
        }.value
        #expect(size > 0)
    }

    @Test func twelveColorPNGSheetIsFast() throws {
        let colors = (0..<12).map { i in ColorValue(oklch: OKLCH(l: 0.35 + Double(i) * 0.05, c: 0.12, h: Double(i) * 30)) }
        let palette = PaletteDocument(name: "Twelve", colors: colors)
        let options = TestPalettes.options { $0.includeAccessibility = true }
        let start = ContinuousClock.now
        let data = try PaletteExporter.export(palette, format: .png, options: options).data
        let elapsed = ContinuousClock.now - start
        print("12-color 1600×900 @2x PNG sheet rendered in \(elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000) ms (\(data.count) bytes)")
        #expect(!data.isEmpty)
    }
}

@Suite("Color formatter")
struct ColorFormatterRegressionTests {
    /// The alpha suffix used to land after the closing parenthesis
    /// ("hsb(…) / 50%"), which ColorParser could not read back.
    @Test func translucentHSBRoundTrips() throws {
        let color = TestPalettes.hex("26465380")
        let text = ColorFormatter.string(color, format: .hsb)
        #expect(text.hasSuffix(" / 50%)"))
        #expect(abs(try ColorParser.parse(text).alpha - 0.5) < 1e-9)
    }
}
