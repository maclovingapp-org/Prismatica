import Foundation
import ColorEngine

/// One-color-per-line value lists.
enum TextExporter {
    static func list(_ context: ExportContext) -> String {
        // Lists use `# ` comment lines: the importer skips them, and a `#`
        // followed by a space can never be mistaken for a hex color.
        var lines = context.headerLines(fallbacks: false).map { "# \($0)" }
        for entry in context.entries {
            let value = value(entry, format: context.format)
            lines.append(context.options.includeNames ? "\(entry.name): \(value)" : value)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func value(_ entry: ExportContext.Entry, format: ExportFormat) -> String {
        switch format {
        case .rgbList: ColorFormatter.string(entry.srgb, format: .rgb)
        case .hslList: ColorFormatter.string(entry.srgb, format: .hsl)
        // `output` is the P3-mapped color in P3 mode, which OKLCH can express.
        case .oklchList: ColorFormatter.oklchCSS(entry.output)
        default: entry.srgb.hexWithAlpha
        }
    }
}

/// `prismatica://palette/264653-2a9d8f?name=Coastal` links.
public enum PaletteShareLink {
    public static let scheme = "prismatica"
    public static let host = "palette"

    public static func url(for palette: PaletteDocument) -> String {
        let colors = palette.swatches.map { swatch -> String in
            let hex = swatch.color.hexWithAlpha.dropFirst().lowercased()
            return String(hex)
        }
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+#?/")
        let name = palette.name.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        let base = "\(scheme)://\(host)/\(colors.joined(separator: "-"))"
        return name.isEmpty ? base : "\(base)?name=\(name)"
    }
}
