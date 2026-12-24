import Foundation
import Testing
import ColorEngine
@testable import PrismaticaCore

/// Palettes come from files and links other people made. Whatever is in them, importing ends in an error or in a
/// palette that can be shown, saved and exported.
@Suite("Hostile imports", .serialized)
struct HostileImportTests {
    private func use(_ palettes: [PaletteDocument], _ source: String) throws {
        let options = TestPalettes.options { $0.width = 320; $0.height = 200; $0.imageScale = 1; $0.includeAccessibility = true; $0.colorSpace = .displayP3 }
        for palette in palettes {
            for color in palette.colors {
                #expect(color.isFinite, "\(source)")
                _ = ColorNaming.name(for: color)
            }
            _ = try JSONEncoder().encode(palette)
            for format in ExportFormat.allCases { _ = try PaletteExporter.export(palette, format: format, options: options) }
        }
    }

    @Test(arguments: [
        "rgb(1e300, 0, 0)", "rgb(1e999 0 0)", "rgb(nan 0 0)", "rgb(-1e300 5 5 / 1e300)", "oklch(1e300 1e300 1e300)", "oklch(0.5 0.1 1e308)",
        "oklab(1e200 1e200 1e200)", "hsl(1e300 100% 50%)", "hsl(inf 1 1)", "hsv(-1e300, 1e300, 1e300)", "color(display-p3 1e300 0 0)",
        "color(srgb 1e155 -1e155 0)",
        #"{"a":{"colorSpace":"srgb","components":[1e308,0,0]}}"#, #"{"a":{"colorSpace":"oklch","components":[1,1e200,1e300]}}"#,
        #"{"a":{"colorSpace":"display-p3","components":[-1e200,1e200,0],"alpha":-1e300}}"#, #"{"a":"{a}"}"#, #"{"a":"{b}","b":"{a}"}"#,
        #"{"generator":"Prismatica","colorSpace":"display-p3","colors":[{"gamut":"p3","displayP3":[1e300,0,0]}]}"#,
        "prismatica://palette/FF0000", "prismatica://palette/FF0000-00FF00?name=%00%0A", "--a: rgb(1e300 0 0);",
        "GIMP Palette\nName: x\n999999999999999999999 0 0 big\n1 2 3\n",
    ])
    func extremeNumbers(_ text: String) throws {
        guard let palettes = try? PaletteImporter.importText(text) else { return }
        try use(palettes, text)
    }

    @Test func extremeSwatchFiles() throws {
        func file(_ model: String, _ values: [Float], count: UInt32 = 1) -> Data {
            func big<T: FixedWidthInteger>(_ value: T) -> Data { withUnsafeBytes(of: value.bigEndian) { Data($0) } }
            let body = big(UInt16(2)) + big(UInt16(65)) + big(UInt16(0)) + Data(model.utf8) + values.map { big($0.bitPattern) }.reduce(Data(), +) + big(UInt16(0))
            return Data("ASEF".utf8) + big(UInt16(1)) + big(UInt16(0)) + big(count) + big(UInt16(1)) + big(UInt32(body.count)) + body
        }
        let huge = Float.greatestFiniteMagnitude
        for (model, values) in [("LAB ", [huge, -huge, huge]), ("RGB ", [huge, -huge, 0]), ("CMYK", [huge, -huge, huge, -huge]), ("Gray", [-huge])] {
            guard let palettes = try? PaletteImporter.importPalettes(from: file(model, values), filename: "x.ase") else { continue }
            try use(palettes, model)
        }
        #expect(throws: ImportError.self) { try PaletteImporter.importPalettes(from: file("RGB ", [1, 1, 1], count: .max), filename: "x.ase") }
    }

    @Test func linksAreReadNotFetched() throws {
        let link = URL(string: "https://coolors.co/264653-2a9d8f-e9c46a")!
        #expect(try PaletteImporter.importPalettes(contentsOf: link).first?.swatches.count == 3)
        #expect(throws: ImportError.self) { try PaletteImporter.importPalettes(contentsOf: URL(string: "https://example.invalid/palette.json")!) }
    }

    @Test func enormousFilesAreRefusedUnread() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(FileManager.default.createFile(atPath: url.path, contents: nil))
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: 5_000_000_000)
        try handle.close()
        #expect(throws: ImportError.self) { try PaletteImporter.importPalettes(contentsOf: url) }
    }

    /// Damages real exports in many ways.
    @Test func damagedFiles() throws {
        var random = SplitMix64(state: 7)
        var imported = 0
        for format in [ExportFormat.ase, .gpl, .jsonTokens, .cssVariables, .cssOKLCH, .tailwind, .hexList] {
            let options = TestPalettes.options { $0.colorSpace = .displayP3 }
            let original = try PaletteExporter.export(TestPalettes.coastal, format: format, options: options).data
            for _ in 0..<150 {
                var data = original
                for _ in 0..<Int(random.next() % 6 + 1) {
                    let at = Int(random.next() % UInt64(data.count))
                    switch random.next() % 3 {
                    case 0: data[at] = UInt8(truncatingIfNeeded: random.next())
                    case 1: data.removeSubrange(at..<min(data.count, at + 5))
                    default: data.insert(contentsOf: "9e99".utf8, at: at)
                    }
                }
                guard let palettes = try? PaletteImporter.importPalettes(from: data, filename: "x.\(format.fileExtension)") else { continue }
                imported += palettes.count
                for color in palettes.flatMap(\.colors) { #expect(color.isFinite) }
                if imported.isMultiple(of: 20) { try use(palettes, "\(format)") }
            }
        }
        #expect(imported > 100)
    }

    @Test func largeTextFilesAreQuick() throws {
        let lines = (0..<4_000).map { "Color \($0): #\(String(format: "%06X", $0 * 4_099 % 0xFFFFFF))" }.joined(separator: "\n")
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        let palettes = try PaletteImporter.importText(lines)
        print("PERF import 4,000 lines: \((clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1_000_000) ms")
        #expect(palettes.reduce(0) { $0 + $1.swatches.count } == 4_000)
        let names = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        for color in palettes.prefix(100).flatMap(\.colors) { _ = ColorNaming.name(for: color) }
        print("PERF name 2,000 colors: \((clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - names) / 1_000_000) ms")
    }

    /// Names of plain grays, and names whose hue is far from the color's.
    @Test func namesFitTheirColors() {
        for level in 0...255 {
            let gray = ColorValue(r8: level, g8: level, b8: level)
            let entry = ColorNaming.nearest(to: gray, count: 1)[0]
            if entry.color.oklch.c >= 0.03 { Issue.record("gray \(level) is called \(entry.name)") }
        }
        var wrong: [String] = []
        for r in stride(from: 0, through: 255, by: 15) { for g in stride(from: 0, through: 255, by: 15) { for b in stride(from: 0, through: 255, by: 15) {
            let color = ColorValue(r8: r, g8: g, b8: b)
            let entry = ColorNaming.nearest(to: color, count: 1)[0]
            guard color.oklch.c > 0.05 else { continue }
            let turn = abs(entry.color.oklch.h - color.oklch.h).truncatingRemainder(dividingBy: 360)
            if min(turn, 360 - turn) > 45 { wrong.append("\(color.hex) \(entry.name)") }
        } } }
        #expect(wrong.isEmpty, "\(wrong.count): \(wrong.prefix(20))")
        #expect(ColorNaming.name(for: ColorValue(hex: "#003C00")!) == "Dark Green")
    }
}
