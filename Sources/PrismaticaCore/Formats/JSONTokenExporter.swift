import Foundation
import ColorEngine

/// Prismatica's JSON: an ordered `colors` array whose entries double as
/// W3C design tokens (`$type` / `$value`) and carry every representation the
/// importer needs to restore the palette exactly.
enum JSONTokenExporter {
    /// Identifies Prismatica's own JSON on import.
    static let generator = "Prismatica"
    static let formatVersion = 1.0

    static func json(_ context: ExportContext) -> String {
        let p3 = context.usesDisplayP3
        var root: [(key: String, value: JSONValue)] = [
            ("$description", .string(context.headerLines().joined(separator: ". "))),
            ("name", .string(context.palette.name)),
            ("colorSpace", .string(p3 ? "display-p3" : "srgb")),
            ("generator", .string(generator)),
            ("version", .number(formatVersion)),
            ("colors", .array(context.entries.map { color($0, p3: p3) })),
        ]
        if context.options.includeAccessibility {
            root.append(("accessibility", accessibility(context)))
        }
        return JSONValue.object(root).prettyPrinted() + "\n"
    }

    private static func color(_ entry: ExportContext.Entry, p3: Bool) -> JSONValue {
        let srgb = entry.srgb.srgbMappedRGB
        // In sRGB mode `output` is the sRGB-mapped color, so both channel sets
        // describe the same (mapped) color the header promises.
        let displayP3 = entry.output.displayP3MappedRGB
        let lch = entry.output.oklch
        let original = entry.swatch.color
        let gamut: String = switch original.containingGamut {
        case .sRGB: "srgb"
        case .displayP3: "display-p3"
        case nil: "beyond-p3"
        }
        let value = p3 ? ColorFormatter.string(entry.output, format: .displayP3) : entry.srgb.hexWithAlpha
        return .object([
            ("token", .string(entry.token)),
            ("name", .string(entry.name)),
            ("role", entry.swatch.role.map { .string($0.rawValue) } ?? .null),
            ("hex", .string(entry.srgb.hexWithAlpha)),
            ("alpha", .number(rounded(original.alpha))),
            ("srgb", channels(srgb)),
            ("displayP3", channels(displayP3)),
            ("oklch", .object([("l", .number(rounded(lch.l))), ("c", .number(rounded(lch.c))), ("h", .number(rounded(lch.h, 2)))])),
            ("gamut", .string(gamut)),
            ("$type", .string("color")),
            ("$value", .string(value)),
        ])
    }

    private static func accessibility(_ context: ExportContext) -> JSONValue {
        let robustness = ColorVisionRobustness.evaluate(context.entries.map(\.srgb))
        let contrast: [JSONValue] = context.entries.map { entry in
            let onWhite = Contrast.report(entry.srgb, on: .white)
            let onBlack = Contrast.report(entry.srgb, on: .black)
            return .object([
                ("token", .string(entry.token)),
                ("vsWhite", .number(rounded(onWhite.ratio, 2))),
                ("vsWhiteLevel", .string(onWhite.badge)),
                ("vsBlack", .number(rounded(onBlack.ratio, 2))),
                ("vsBlackLevel", .string(onBlack.badge)),
            ])
        }
        return .object([
            ("contrast", .array(contrast)),
            ("colorVisionRobustness", .object([
                ("score", .number(rounded(robustness.score, 1))),
                ("confusedPairs", .number(Double(Set(robustness.confusedPairs.map { [$0.first, $0.second] }).count))),
                ("note", .string("Color-vision simulations (protanopia, deuteranopia, tritanopia) are approximations of typical perception.")),
            ])),
        ])
    }

    private static func channels(_ rgb: RGB) -> JSONValue {
        .array([.number(rounded(rgb.r)), .number(rounded(rgb.g)), .number(rounded(rgb.b))])
    }

    private static func rounded(_ value: Double, _ decimals: Int = 4) -> Double {
        let scale = pow(10, Double(decimals))
        return (value * scale).rounded() / scale
    }
}
